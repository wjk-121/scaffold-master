package com.scaffold.system.service;

import com.scaffold.common.exception.BusinessException;
import com.scaffold.system.domain.AuthUserRow;
import com.scaffold.system.mapper.AuthMapper;
import com.scaffold.system.mapper.FactorMapper;
import dev.samstevens.totp.code.DefaultCodeGenerator;
import dev.samstevens.totp.qr.QrData;
import dev.samstevens.totp.qr.ZxingPngQrGenerator;
import dev.samstevens.totp.secret.DefaultSecretGenerator;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.security.crypto.encrypt.Encryptors;
import org.springframework.security.crypto.encrypt.TextEncryptor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Duration;
import java.util.*;

@Service
public class FactorService {
    private final AuthMapper accounts;
    private final FactorMapper bindings;
    private final StringRedisTemplate redis;
    private final String master;
    private final String prefix;
    private final SecureRandom random = new SecureRandom();

    public FactorService(AuthMapper accounts, FactorMapper bindings, StringRedisTemplate redis,
                         @Value("${MFA_MASTER_KEY:}") String master, @Value("${DB_NAME:scaffold_system}") String database) {
        this.accounts = accounts;
        this.bindings = bindings;
        this.redis = redis;
        this.master = master;
        this.prefix = "factor:" + database + ":";
    }

    public record State(boolean installed, boolean configured, boolean bound, int remaining) {}
    public record Setup(String id, String qr, String secret) {}

    private boolean configured() { return master.strip().length() >= 32; }

    private TextEncryptor vault(long id) {
        if (!configured()) throw new BusinessException("验证器服务配置不完整，请联系管理员");
        return Encryptors.delux(master, String.format(Locale.ROOT, "%016x", id));
    }

    @Transactional
    public State state(long id) {
        boolean installed = bindings.installed() > 0;
        var row = installed ? bindings.lock(id) : null;
        int remaining = row == null || row.hashes().isEmpty() ? 0 : row.hashes().split(",").length;
        return new State(installed, configured(), row != null, remaining);
    }

    // 首次核验通过后只提供有效两分钟的申请编号。旧库未配置此功能时不改变原来的登录行为。
    public String challenge(AuthUserRow user) {
        if (bindings.installed() == 0) {
            if (!master.isBlank()) throw new BusinessException("请先完成验证器数据表升级");
            return null;
        }
        String revision = bindings.revision(user.getId());
        if (revision == null) return null;
        if (!configured()) throw new BusinessException("验证器服务配置不完整，请联系管理员");
        String ticket = UUID.randomUUID().toString();
        redis.opsForValue().set(prefix + "login:" + ticket, user.getId() + ":" + revision + ":" + user.getUsername(), Duration.ofMinutes(2));
        return ticket;
    }

    // 动态码、恢复码、设置核验都按账号限制尝试次数。换申请编号不能重置本人的计数。
    private void limit(long id) {
        String key = prefix + "attempt:" + id;
        Long attempts = redis.opsForValue().increment(key);
        if (Long.valueOf(1).equals(attempts)) redis.expire(key, Duration.ofMinutes(5));
        if (attempts == null || attempts > 5) throw new BusinessException("尝试过多，请 5 分钟后重新操作");
    }

    private long match(String secret, String code, long last) {
        long now = System.currentTimeMillis() / 30000;
        if (code.matches("[0-9]{6}")) {
            try {
                var generator = new DefaultCodeGenerator();
                for (long step = now - 1; step <= now + 1; step++) {
                    if (step > last && generator.generate(secret, step).equals(code)) return step;
                }
            } catch (Exception e) {
                throw new BusinessException("验证器暂不可用，请联系管理员");
            }
        }
        throw new BusinessException("动态码不正确或已使用，请等待新码");
    }

    // 恢复码使用独立随机值，保存摘要。用户可以带分隔符输入，核对后删除对应摘要。
    private String digest(String value) {
        try {
            byte[] raw = value.replace("-", "").strip().toUpperCase(Locale.ROOT).getBytes(StandardCharsets.US_ASCII);
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(raw));
        } catch (java.security.NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    // 绑定开始。中途离开只留下五分钟的加密草稿，尚未确认保存恢复码就不会改变登录条件。
    public Setup start(AuthUserRow user, String session) {
        long id = user.getId();
        if (bindings.installed() == 0 || bindings.revision(id) != null) throw new BusinessException("无法开始绑定，请刷新设置");
        String secret = new DefaultSecretGenerator().generate();
        String sealed = vault(id).encrypt(secret);
        var data = new QrData.Builder().issuer("Scaffold").label(user.getUsername()).secret(secret).digits(6).period(30).build();
        String qr;
        try {
            qr = "data:image/png;base64," + Base64.getEncoder().encodeToString(new ZxingPngQrGenerator().generate(data));
        } catch (Exception e) {
            throw new BusinessException("无法生成二维码，请稍后重试");
        }
        String request = UUID.randomUUID().toString();
        redis.opsForValue().set(draft(id, session, request), sealed, Duration.ofMinutes(5));
        return new Setup(request, qr, secret);
    }

    private String draft(long id, String session, String request) {
        return prefix + "setup:" + id + ":" + session + ":" + request;
    }

    public void cancel(long id, String session, String request) {
        String key = draft(id, session, request);
        redis.delete(List.of(key, key + ":checked"));
    }

    public List<String> check(long id, String session, String request, String code) {
        String key = draft(id, session, request);
        String sealed = redis.opsForValue().get(key);
        if (sealed == null) throw new BusinessException("绑定已过期，请重新开始");
        limit(id);
        long step = match(vault(id).decrypt(sealed), code, -1);
        if (redis.opsForValue().getAndDelete(key) == null) throw new BusinessException("绑定已取消或过期");
        List<String> codes = new ArrayList<>();
        for (int i = 0; i < 8; i++) {
            byte[] bytes = new byte[12];
            random.nextBytes(bytes);
            codes.add(HexFormat.of().withUpperCase().formatHex(bytes)
                    .replaceAll("(.{6})(?=.)", "$1-"));
        }
        String hashes = String.join(",", codes.stream().map(this::digest).toList());
        redis.opsForValue().set(key + ":checked", sealed + "|" + step + "|" + hashes, Duration.ofMinutes(5));
        redis.delete(prefix + "attempt:" + id);
        return codes;
    }

    @Transactional
    public void enable(long userId, String username, String session, String request, boolean saved) {
        if (!saved) throw new BusinessException("请先保存恢复码");
        String data = redis.opsForValue().getAndDelete(draft(userId, session, request) + ":checked");
        if (data == null) throw new BusinessException("绑定已过期，请重新开始");
        String[] fields = data.split("[|]", 3);
        // 主键固定为用户编号，其他窗口已经完成绑定时不能覆盖。
        bindings.bind(userId, new FactorMapper.Binding(request, fields[0], fields[2], Long.parseLong(fields[1])), username);
    }
    // 绑定结束

    private void verify(AuthUserRow user, FactorMapper.Binding row, String code) {
        limit(user.getId());
        long step = row.lastStep();
        String hashes = row.hashes();
        if (code.matches("[0-9]{6}")) {
            step = match(vault(user.getId()).decrypt(row.sealed()), code, step);
        } else {
            List<String> available = new ArrayList<>(Arrays.asList(hashes.split(",")));
            if (!available.remove(digest(code))) throw new BusinessException("恢复码不正确或已使用");
            hashes = String.join(",", available);
        }
        bindings.consumed(user.getId(), step, hashes, user.getUsername());
        redis.delete(prefix + "attempt:" + user.getId());
    }

    @Transactional
    public AuthUserRow complete(String ticket, String code) {
        String key = prefix + "login:" + ticket;
        String target = redis.opsForValue().get(key);
        if (target == null) throw new BusinessException("登录验证已过期，请重新登录");
        String[] parts = target.split(":", 3);
        AuthUserRow user = accounts.selectUserByUsername(parts[2]);
        if (user == null || !user.getId().toString().equals(parts[0]) || !Integer.valueOf(1).equals(user.getStatus())) {
            throw new BusinessException("账号状态已变更，请重新登录");
        }
        var row = bindings.lock(user.getId());
        if (row == null || !row.revision().equals(parts[1])) throw new BusinessException("验证器已变更，请重新登录");
        verify(user, row, code);
        if (!target.equals(redis.opsForValue().getAndDelete(key))) throw new BusinessException("登录验证已结束，请重新登录");
        return user;
    }

    @Transactional
    public void remove(AuthUserRow user, String code) {
        if (!configured() || bindings.installed() == 0) throw new BusinessException("验证器服务尚未就绪");
        var row = bindings.lock(user.getId());
        if (row == null) throw new BusinessException("尚未绑定验证器");
        verify(user, row, code);
        bindings.remove(user.getId());
    }
}
