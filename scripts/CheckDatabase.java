import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Properties;
import java.util.regex.Pattern;

/**
 * 环境检查专用。由 JDK 直接运行源码，复用 Maven 已下载的 MySQL 驱动。
 * 常规检查只返回固定状态、版本数字和模板字段名。身份模式只向父进程返回安装摘要。
 */
class CheckDatabase {
    // 按当前 V1、V3、V4 建表脚本的一行一个字段格式读取，永远不向数据库提交文件内容。
    // 只比较表名、字段名和基本类型。以后若改用 ALTER TABLE，需要同步调整这里的结构来源。
    static Map<String, String> expectedColumns() throws Exception {
        var expected = new LinkedHashMap<String, String>();
        var table = Pattern.compile("CREATE TABLE IF NOT EXISTS (\\w+) \\((.*?)\\) ENGINE=", Pattern.DOTALL);
        var column = Pattern.compile("(?m)^\\h+([a-z][a-z0-9_]*)\\h+([A-Z]+)\\b");
        for (String file : new String[]{"V1__init_schema.sql", "V3__access.sql", "V4__auth_factor.sql"}) {
            var tables = table.matcher(Files.readString(Path.of("scaffold-system", "sql", file)));
            int beforeFile = expected.size();
            while (tables.find()) {
                int beforeTable = expected.size();
                var columns = column.matcher(tables.group(2));
                while (columns.find()) {
                    expected.put(tables.group(1) + "." + columns.group(1), columns.group(2));
                }
                if (expected.size() == beforeTable) throw new IllegalStateException();
            }
            if (expected.size() == beforeFile) throw new IllegalStateException();
        }
        return expected;
    }

    public static void main(String[] args) {
        try {
            Class.forName("com.mysql.cj.jdbc.Driver");
            var props = new Properties();
            // 与开发环境使用相同的连接选项，账号和密码只从这个子进程的环境中读取。
            props.setProperty("user", System.getenv("DB_USERNAME"));
            props.setProperty("password", System.getenv("DB_PASSWORD"));
            props.setProperty("connectionTimeZone", System.getenv("DB_TIMEZONE"));
            props.setProperty("connectTimeout", "3000");
            props.setProperty("socketTimeout", "4000");
            props.setProperty("useSSL", "false");
            props.setProperty("allowPublicKeyRetrieval", "true");
            String url = "jdbc:mysql://" + System.getenv("DB_HOST") + ":" + System.getenv("DB_PORT")
                    + "/" + System.getenv("DB_NAME");
            try (var db = DriverManager.getConnection(url, props); var query = db.createStatement()) {
                db.setReadOnly(true);
                // 新建库另有项目编号。即使库名和服务器相同，其他项目也不能重新绑定它。
                boolean marked;
                try (var rows = query.executeQuery("SELECT 1 FROM information_schema.tables WHERE table_schema=DATABASE() AND table_name='scaffold_project'")) {
                    marked = rows.next();
                }
                if (marked) {
                    try (var rows = query.executeQuery("SELECT instance_id FROM scaffold_project WHERE id=1")) {
                        String expected = System.getenv("DB_PROJECT_INSTANCE");
                        if (expected == null || !rows.next() || !expected.equals(rows.getString(1))) {
                            System.out.println("WRONG_INSTANCE");
                            return;
                        }
                    }
                }
                // V3 已记录库名和服务器编号。先和当前连接核对，再给本机登记使用。
                // 不读取管理员账号，不把原始服务器编号放入日志，也不修改旧库的表结构。
                if (args.length > 0) {
                    try (var rows = query.executeQuery("SELECT SHA2(CONCAT(LOWER(server_id), ':', db_name), 256) "
                            + "FROM sys_installation WHERE id=1 AND db_name=DATABASE() AND server_id=@@server_uuid")) {
                        if (!rows.next()) {
                            System.out.println("WRONG_INSTANCE");
                            return;
                        }
                        String identity = rows.getString(1);
                        if ("--identity".equals(args[0])) {
                            System.out.println("IDENTITY " + identity);
                            return;
                        }
                        if (!args[0].equalsIgnoreCase(identity)) {
                            System.out.println("WRONG_INSTANCE");
                            return;
                        }
                    }
                }
                var meta = db.getMetaData();
                System.out.println("VERSION " + meta.getDatabaseMajorVersion() + "." + meta.getDatabaseMinorVersion());

                // 允许衍生项目增加业务表和字段，缺少模板字段或基本类型不一致才报告差异。
                var expected = expectedColumns();
                var actual = new LinkedHashMap<String, String>();
                try (var rows = query.executeQuery("SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE "
                        + "FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE()")) {
                    while (rows.next()) actual.put(rows.getString(1) + "." + rows.getString(2), rows.getString(3));
                }
                var missing = expected.entrySet().stream()
                        .filter(e -> !e.getValue().equalsIgnoreCase(actual.get(e.getKey()))).toList();
                if (!missing.isEmpty()) {
                    System.out.println("DIFF " + missing.size() + " " + missing.get(0).getKey());
                    return;
                }
                long tables = expected.keySet().stream().map(k -> k.substring(0, k.indexOf('.'))).distinct().count();
                System.out.println("SCHEMA " + tables + " " + expected.size());

                // 只读取安装标记及基础数据是否存在。尚未创建管理员的全新库也可以正常通过。
                try (var rows = query.executeQuery("SELECT "
                        + "EXISTS(SELECT 1 FROM sys_installation WHERE id=1 AND db_name=DATABASE() AND server_id=@@server_uuid),"
                        + "EXISTS(SELECT 1 FROM sys_role WHERE role_code='super_admin'), EXISTS(SELECT 1 FROM sys_menu)")) {
                    rows.next();
                    System.out.println(rows.getBoolean(1) ? "BOUND" : "WRONG_INSTANCE");
                    System.out.println(rows.getBoolean(2) && rows.getBoolean(3) ? "DEFAULTS" : "NO_DEFAULTS");
                }
            }
        } catch (SQLException error) {
            // 输出编号供上层给出中文建议，避免原始异常带出数据库账号。
            System.out.println("SQL " + error.getErrorCode());
        } catch (Exception error) {
            System.out.println("CHECK_FAILED");
        }
    }
}
