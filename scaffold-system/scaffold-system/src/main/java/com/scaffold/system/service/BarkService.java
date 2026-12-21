package com.scaffold.system.service;

import com.scaffold.common.exception.BusinessException;
import com.scaffold.common.validation.FormText;
import com.scaffold.framework.security.CaptchaService;
import com.scaffold.system.domain.AuthUserRow;
import com.scaffold.system.domain.vo.LoginResponse;
import com.scaffold.system.mapper.BarkMapper;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.data.redis.core.script.DefaultRedisScript;
import org.springframework.security.crypto.encrypt.Encryptors;
import org.springframework.security.crypto.encrypt.TextEncryptor;
import org.springframework.stereotype.Service;

import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.time.Duration;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;
import java.util.regex.Pattern;

@Service
public class BarkService {
    private static final SecureRandom RANDOM = new SecureRandom();
    private static final Pattern DEVICE = Pattern.compile("(?:(?:https://)?api[.]day[.]app/)?([a-zA-Z0-9_-]{8,128})/?");
    // 核对、累计错误和删除在同一次 Redis 操作中完成，同一个码只允许成功一次。
    private static final DefaultRedisScript<Long> CONSUME = new DefaultRedisScript<>("""
            local code = redis.call('get', KEYS[1])
            if not code then return 0 end
            if code == ARGV[1] then
                redis.call('del', KEYS[1], KEYS[2])
                return 1
            end
            local fails = redis.call('incr', KEYS[2])
            if fails == 1 then redis.call('expire', KEYS[2], 300) end
            if fails >= 5 then redis.call('del', KEYS[1], KEYS[2]) end
            return 0
            """, Long.class);
    private final AuthService auth;
    private final BarkMapper bindings;
    private final BarkGateway gateway;
    private final StringRedisTemplate redis;
    private final CaptchaService captcha;
    private final String secret;
    private final String prefix;

    public BarkService(AuthService auth, BarkMapper bindings, BarkGateway gateway, StringRedisTemplate redis,
                       CaptchaService captcha, @Value("${BARK_MASTER_KEY:}") String secret,
                       @Value("${DB_NAME:scaffold_system}") String database) {
        this.auth = auth;
        this.bindings = bindings;
        this.gateway = gateway;
        this.redis = redis;
        this.captcha = captcha;
        this.secret = secret;
        this.prefix = "bark:" + database + ":";
    }

    public boolean enabled() {
        return secret.strip().length() >= 32;
    }

    private TextEncryptor vault(long id) {
        if (!enabled()) throw new BusinessException("服务器尚未启用 Bark，请使用密码登录");
        return Encryptors.delux(secret, String.format(Locale.ROOT, "%016x", id));
    }

    static String device(String input) {
        // 与设备设置页一致，粘贴地址时不能把控制字符误当成首尾空格。
        FormText.check(input, "设备标识", 256, false);
        var match = DEVICE.matcher(input == null ? "" : input.strip());
        if (!match.matches()) throw new BusinessException("请输入 Bark Key 或 https://api.day.app/设备标识");
        return match.group(1);
    }

    public Map<String, Object> settings(boolean local) {
        String hint = bindings.hint(auth.currentUserRow().getId());
        return Map.of("enabled", enabled(), "local", local, "mask", hint == null ? "" : "•••• " + hint);
    }

    private String readKey(long id, String sealed) {
        if (sealed == null) throw new BusinessException("请先填写 Bark Key");
        try {
            return vault(id).decrypt(sealed);
        } catch (IllegalStateException e) {
            throw new BusinessException("无法读取绑定，请重新绑定设备");
        }
    }

    /** 保存前先验证当前密码。测试只发送一条不含业务信息的消息，不改变绑定。 */
    public void change(String password, String action, String input) {
        AuthUserRow user = auth.verifyCurrent(password);
        long id = user.getId();
        if ("remove".equals(action)) {
            bindings.remove(id);
        } else if ("test".equals(action)) {
            String key = input == null || input.isBlank() ? readKey(id, bindings.sealed(id)) : device(input);
            if (!enabled()) throw new BusinessException("服务器尚未启用 Bark");
            gateway.send(key, "推送测试，请在手机上确认是否收到。");
        } else if ("save".equals(action)) {
            String key = device(input);
            bindings.save(id, vault(id).encrypt(key), key.substring(key.length() - 4), user.getUsername());
        } else throw new BusinessException("请选择有效操作");
    }

    // 按账号编号去重，手机号、邮箱和用户名共用同一个冷却时间。不存在的账号使用相同反馈。
    public void send(String account, String uuid, String answer) {
        if (!enabled()) throw new BusinessException("请使用密码登录");
        AuthUserRow user = auth.findLogin(account);
        String subject = user == null ? "unknown-" + UUID.nameUUIDFromBytes(account.getBytes(StandardCharsets.UTF_8)) : user.getId().toString();
        String limit = prefix + "wait:" + subject;
        if (!captcha.verify(uuid, answer, "bark", account)) throw new BusinessException("安全验证错误或已过期");
        if (Boolean.TRUE.equals(redis.hasKey(limit))) return;
        if (!Boolean.TRUE.equals(redis.opsForValue().setIfAbsent(limit, "1", Duration.ofSeconds(120)))) return;
        if (user == null || !Integer.valueOf(1).equals(user.getStatus()) || auth.currentRoles(user).contains("super_admin")) return;
        String sealed = bindings.sealed(user.getId());
        if (sealed == null) return;
        String code = String.format(Locale.ROOT, "%06d", RANDOM.nextInt(1000000));
        String slot = slot(user, sealed);
        redis.delete(List.of(slot, slot + ":errors"));
        try {
            gateway.send(readKey(user.getId(), sealed), "登录验证码 " + code + "，5 分钟内有效，请勿转发。");
            redis.opsForValue().set(slot, code, Duration.ofMinutes(5));
        } catch (BusinessException ignored) {
            // 匿名请求不能探测账号是否存在、是否绑定。用户可以改用密码，或登录后测试通道。
        }
    }

    // 换绑会生成新的密文，之前手机上的旧验证码随即失效。
    private String slot(AuthUserRow user, String sealed) {
        return prefix + "code:" + user.getId() + ":" + UUID.nameUUIDFromBytes(sealed.getBytes(StandardCharsets.UTF_8));
    }

    public LoginResponse login(String account, String code) {
        AuthUserRow user = auth.findLogin(account);
        if (enabled() && user != null && code != null && code.matches("[0-9]{6}") && !auth.currentRoles(user).contains("super_admin")) {
            String sealed = bindings.sealed(user.getId());
            if (sealed != null) {
                String slot = slot(user, sealed);
                if (Long.valueOf(1).equals(redis.execute(CONSUME, List.of(slot, slot + ":errors"), code))) return auth.signIn(user);
            }
        }
        throw new BusinessException("账号或登录验证码错误，或验证码已失效");
    }
}
