package com.scaffold.framework.security;

public interface PermissionResolver {

    /** 账号被彻底移除后，即便新用户用了相同的手机号，也不能接收旧会话。 */
    boolean isCurrentAccount(String username, Long userId);

    boolean hasPermission(String username, String permission);
}
