package com.scaffold.framework.security;

import io.jsonwebtoken.JwtException;
import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Keys;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import javax.crypto.SecretKey;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Date;
import java.util.UUID;

@Service
public class JwtService {

    private static final Logger log = LoggerFactory.getLogger(JwtService.class);
    private final String secret;
    private final long expiresSeconds;

    public JwtService(
            @Value("${scaffold.jwt.secret}") String secret,
            @Value("${scaffold.jwt.expires-seconds}") long expiresSeconds
    ) {
        if (secret == null || secret.isBlank() || secret.getBytes(StandardCharsets.UTF_8).length < 32) {
            throw new IllegalArgumentException("JWT_SECRET 必须配置为至少 32 字节的非空白密钥");
        }
        this.secret = secret;
        this.expiresSeconds = expiresSeconds;
    }

    public String generateToken(Long userId, String username) {
        return issue(userId, username).token();
    }

    // 登录时把本次生成的编号一起交给服务端登记，不必再解析刚签发的凭证。
    public record Issued(String token, Identity identity) {}

    public Issued issue(Long userId, String username) {
        Instant now = Instant.now();
        String id = UUID.randomUUID().toString();
        String token = Jwts.builder()
                .id(id)
                .subject(username)
                .claim("userId", userId)
                .issuedAt(Date.from(now))
                .expiration(Date.from(now.plusSeconds(expiresSeconds)))
                .signWith(secretKey())
                .compact();
        return new Issued(token, new Identity(username, userId, id));
    }

    // 沿用签发时已有的随机登录编号。设备管理只用该编号区分不同登录，不返回登录凭证。
    public record Identity(String username, Long userId, String loginId) {}

    public String parseUsername(String token) {
        Identity identity = parseIdentity(token);
        return identity == null ? null : identity.username();
    }

    /** 验签一次，同时取出账号与持久编号，供服务端复核。 */
    public Identity parseIdentity(String token) {
        try {
            var claims = Jwts.parser()
                    .verifyWith(secretKey())
                    .build()
                    .parseSignedClaims(token)
                    .getPayload();
            return new Identity(claims.getSubject(), claims.get("userId", Long.class), claims.getId());
        } catch (JwtException | IllegalArgumentException ex) {
            log.debug("JWT解析失败: {}", ex.getMessage());
            return null;
        }
    }

    public long expiresSeconds() {
        return expiresSeconds;
    }

    private SecretKey secretKey() {
        return Keys.hmacShaKeyFor(secret.getBytes(StandardCharsets.UTF_8));
    }
}
