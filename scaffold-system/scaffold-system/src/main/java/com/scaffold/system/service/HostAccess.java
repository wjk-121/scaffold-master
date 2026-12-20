package com.scaffold.system.service;

import com.scaffold.common.exception.BusinessException;
import jakarta.servlet.http.HttpServletRequest;
import java.net.URI;
import java.util.Set;

/** 敏感入口只允许主机浏览器。转发标记只能收紧权限，不能用请求头证明自己来自本机。 */
public final class HostAccess {
    private static final Set<String> LOCAL = Set.of("localhost", "127.0.0.1", "::1", "[::1]", "0:0:0:0:0:0:0:1");
    private HostAccess() {}

    public static boolean local(HttpServletRequest request) {
        if (!LOCAL.contains(request.getRemoteAddr()) || !LOCAL.contains(request.getServerName())) return false;
        for (String header : new String[]{"Forwarded", "X-Forwarded-For", "X-Real-IP", "X-Scaffold-Remote"}) {
            if (request.getHeader(header) != null) return false;
        }
        String origin = request.getHeader("Origin");
        if (origin == null) return true;
        try {
            String host = URI.create(origin).getHost();
            return host != null && LOCAL.contains(host);
        } catch (IllegalArgumentException invalid) {
            return false;
        }
    }

    public static void requireLocal(HttpServletRequest request) {
        if (!local(request)) throw new BusinessException(403, "请在服务器本机使用 localhost 打开此页面");
    }
}
