package com.scaffold.framework.security;

import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.stereotype.Service;

import java.util.Optional;
import java.util.List;
import java.util.ArrayList;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;

@Service
public class TokenStore {

    private static final String TOKEN_KEY_PREFIX = "auth:token:";

    private final StringRedisTemplate redisTemplate;

    public TokenStore(StringRedisTemplate redisTemplate) {
        this.redisTemplate = redisTemplate;
    }

    // 设备指一次登录。不同浏览器可以各自登录，同一台机器可能对应多条记录。
    public record Device(String id, String label, long signedInAt, boolean current) {}

    private String index(Long userId) {
        return "auth:devices:" + userId;
    }

    private String login(Long userId, String id) {
        return "auth:login:" + userId + ":" + id;
    }

    // 只保存便于本人辨认的浏览器和平台名称。浏览器自报信息只用于展示，不能用来判断权限。
    private String deviceLabel() {
        if (!(RequestContextHolder.getRequestAttributes() instanceof ServletRequestAttributes attrs)) return "其他客户端";
        String agent = Optional.ofNullable(attrs.getRequest().getHeader("User-Agent")).orElse("");
        String os = agent.contains("Android") ? "Android" : agent.contains("iPhone") || agent.contains("iPad") ? "iOS"
                : agent.contains("Windows") ? "Windows" : agent.contains("Macintosh") ? "macOS"
                : agent.contains("Linux") ? "Linux" : "其他平台";
        String browser = agent.contains("Edg/") ? "Edge" : agent.contains("Firefox/") ? "Firefox"
                : agent.contains("Chrome/") ? "Chrome" : agent.contains("Safari/") ? "Safari" : "其他浏览器";
        return os + " · " + browser;
    }

    // 登录记录与原凭证同寿命。按账号建立到期时间索引，不扫描其他账号，不在索引内保存凭证。
    public void register(JwtService.Identity identity, long seconds) {
        String id = identity.loginId();
        String account = index(identity.userId());
        long now = System.currentTimeMillis();
        redisTemplate.opsForZSet().removeRangeByScore(account, 0, now);
        redisTemplate.opsForZSet().add(account, id, now + seconds * 1000L);
        redisTemplate.expire(account, seconds, TimeUnit.SECONDS);
        var values = redisTemplate.opsForValue();
        String key = login(identity.userId(), id);
        values.set(key + ":info", now + "|" + deviceLabel(), seconds, TimeUnit.SECONDS);
        values.set(key, identity.username(), seconds, TimeUnit.SECONDS);
    }

    // 入口已核验签名。新登录以服务端有效记录为准，升级前的登录沿用原校验直到过期或主动退出。
    public boolean active(JwtService.Identity identity, String token) {
        if (identity.loginId() != null && identity.userId() != null
                && identity.username().equals(redisTemplate.opsForValue().get(login(identity.userId(), identity.loginId())))) return true;
        return usernameOf(token).filter(identity.username()::equals).isPresent();
    }

    public List<Device> devices(Long userId, String currentId) {
        var sessions = redisTemplate.opsForZSet().reverseRangeByScore(index(userId), System.currentTimeMillis(), Double.MAX_VALUE);
        List<Device> result = new ArrayList<>();
        if (sessions != null && !sessions.isEmpty()) {
            var ids = List.copyOf(sessions);
            var entries = redisTemplate.opsForValue().multiGet(ids.stream().map(id -> login(userId, id) + ":info").toList());
            for (int i = 0; entries != null && i < entries.size(); i++) {
                String entry = entries.get(i);
                if (entry == null) continue;
                int cut = entry.indexOf('|');
                result.add(new Device(ids.get(i), entry.substring(cut + 1), Long.parseLong(entry.substring(0, cut)), ids.get(i).equals(currentId)));
            }
        }
        if (result.stream().noneMatch(Device::current)) result.add(0, new Device("", deviceLabel(), 0, true));
        return result;
    }

    // 只删除账号命名空间内的指定登录。重复退出同一项不会影响其他登录。
    public void endLogin(Long userId, UUID id) {
        String key = login(userId, id.toString());
        redisTemplate.delete(List.of(key, key + ":info"));
        redisTemplate.opsForZSet().remove(index(userId), id.toString());
    }

    public void store(String token, String username, long expiresSeconds) {
        redisTemplate.opsForValue().set(key(token), username, expiresSeconds, TimeUnit.SECONDS);
    }

    public Optional<String> usernameOf(String token) {
        return Optional.ofNullable(redisTemplate.opsForValue().get(key(token)));
    }

    public void revoke(String token) {
        redisTemplate.delete(key(token));
    }

    private String key(String token) {
        return TOKEN_KEY_PREFIX + token;
    }
}
