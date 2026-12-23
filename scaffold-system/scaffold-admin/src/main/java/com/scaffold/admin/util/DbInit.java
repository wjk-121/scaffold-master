package com.scaffold.admin.util;

import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.Statement;
import java.util.Comparator;
import java.util.List;
import java.util.Properties;

/**
 * 本地开发库初始化工具：按版本号顺序导入 ../sql 下的 V*__*.sql。
 * 连接信息与 application-dev.yml 使用同一组环境变量（DB_HOST / DB_PORT / DB_NAME / DB_USERNAME / DB_PASSWORD）。
 * 仅用于空库。日常初始化和升级请由首次初始化入口统一管理。
 */
public class DbInit {

    public static void main(String[] args) throws Exception {
        String host = env("DB_HOST", "localhost");
        String port = env("DB_PORT", "3306");
        String db = env("DB_NAME", "scaffold_system");
        String user = requiredEnv("DB_USERNAME");
        String pass = requiredEnv("DB_PASSWORD");
        if (!db.matches("[A-Za-z0-9_]+")) throw new IllegalArgumentException("DB_NAME 只能包含字母、数字和下划线");
        String zone = env("DB_TIMEZONE", "+08:00");
        String params = "useUnicode=true&characterEncoding=utf8&useSSL=false&allowPublicKeyRetrieval=true&allowMultiQueries=true";
        Properties properties = new Properties();
        properties.setProperty("user", user);
        properties.setProperty("password", pass);
        properties.setProperty("connectionTimeZone", zone);
        properties.setProperty("forceConnectionTimeZoneToSession", "true");
        if (args.length != 0) throw new IllegalArgumentException("已禁止自动重建数据库，请使用首次初始化。");

        try (Connection c = DriverManager.getConnection(String.format("jdbc:mysql://%s:%s/?%s", host, port, params), properties);
             Statement s = c.createStatement()) {
            s.execute("CREATE DATABASE IF NOT EXISTS `" + db + "` DEFAULT CHARSET utf8mb4 COLLATE utf8mb4_general_ci");
        }

        Path sqlDir = Path.of("..", "sql");
        List<Path> files;
        try (var stream = Files.list(sqlDir)) {
            files = stream.filter(f -> f.getFileName().toString().matches("V\\d+__.*\\.sql"))
                    .sorted(Comparator.comparingInt(DbInit::version))
                    .toList();
        }

        try (Connection c = DriverManager.getConnection(String.format("jdbc:mysql://%s:%s/%s?%s", host, port, db, params), properties);
             Statement s = c.createStatement()) {
            // 旧工具不能绕过正式版本校验重放种子数据。
            try (var rows = s.executeQuery("SHOW TABLES")) {
                if (rows.next()) throw new IllegalStateException("非空数据库请通过首次初始化检查版本。");
            }
            for (Path f : files) {
                System.out.println("导入: " + f.getFileName());
                s.execute(Files.readString(f));
            }
        }
        System.out.println("数据库初始化完成");
    }

    private static int version(Path file) {
        String name = file.getFileName().toString();
        return Integer.parseInt(name.substring(1, name.indexOf("__")));
    }

    // 初始化工具也必须明确提供连接账号和密码，避免未配置时误用模板作者的本机账号。
    // 只提示缺少哪个变量，异常信息中不带任何实际凭据。
    private static String requiredEnv(String key) {
        String value = System.getenv(key);
        if (value == null || value.isBlank()) {
            throw new IllegalArgumentException("请先配置数据库环境变量 " + key);
        }
        return value;
    }

    private static String env(String key, String fallback) {
        String value = System.getenv(key);
        return value == null || value.isBlank() ? fallback : value;
    }
}
