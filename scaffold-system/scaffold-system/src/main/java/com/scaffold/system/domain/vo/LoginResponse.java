package com.scaffold.system.domain.vo;

public record LoginResponse(String token, long expiresIn, String factorTicket) {
    // 未启用验证器的账号仍然一次登录。等待二次核验时没有访问凭证。
    public LoginResponse(String token, long expiresIn) { this(token, expiresIn, null); }
}
