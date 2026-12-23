import java.sql.*;
import java.util.*;
import java.nio.file.*;
import java.security.MessageDigest;
import org.flywaydb.core.Flyway;

// 仅由初始化入口调用。管理账号只供这个短期子进程使用，不参与 Spring Boot 启动。
class Migrate {
    static String env(String key) { return Objects.requireNonNull(System.getenv(key)); }
    static String scalar(Statement s, String sql) throws SQLException {
        try (var rows = s.executeQuery(sql)) { return rows.next() ? rows.getString(1) : ""; }
    }
    static void require(boolean ok, String message) {
        if (!ok) throw new IllegalStateException(message);
    }

    // 接管前逐项核对模板字段、安装归属和基础记录。历史基线另存脚本摘要，避免 baseline 跳过校验。
    static String baselineHash(int version) throws Exception {
        var hash = MessageDigest.getInstance("SHA-256");
        try (var files = Files.list(Path.of("scaffold-system/sql"))) {
            for (Path file : files.sorted().toList()) {
                if (file.getFileName().toString().matches("V[1-" + version + "]__.*\\.sql"))
                    hash.update(Files.readString(file).replace("\r\n","\n").getBytes(java.nio.charset.StandardCharsets.UTF_8));
            }
        }
        return "verified-" + HexFormat.of().formatHex(hash.digest());
    }

    static void migrate(Connection db, String url, Properties admin, String mode, String name) throws Exception {
        try (var s = db.createStatement()) {
            var fields = new HashMap<String,String>();
            try (var rs = s.executeQuery("SELECT TABLE_NAME,COLUMN_NAME,DATA_TYPE FROM information_schema.columns WHERE table_schema=DATABASE()")) {
                while (rs.next()) fields.put(rs.getString(1)+"."+rs.getString(2),rs.getString(3));
            }
            boolean tracked = fields.containsKey("flyway_schema_history.installed_rank");
            boolean empty = fields.isEmpty();
            int version = fields.containsKey("sys_auth_factor.user_id") ? 4 : 3;
            if (tracked) {
                require(scalar(s,"SELECT COUNT(*) FROM flyway_schema_history WHERE success=0").equals("0"),"PARTIAL");
                require(!scalar(s,"SELECT COUNT(*) FROM flyway_schema_history").equals("0"),"PARTIAL");
                String baseline = scalar(s,"SELECT version FROM flyway_schema_history WHERE type='BASELINE'");
                if (!baseline.isBlank()) {
                    if (!baseline.equals("0")) require(Set.of("3","4").contains(baseline) && baselineHash(Integer.parseInt(baseline)).equals(
                        scalar(s,"SELECT description FROM flyway_schema_history WHERE type='BASELINE'")),"HISTORY");
                }
            }
            if (!empty) {
                for (var entry : CheckDatabase.expectedColumns().entrySet()) {
                    if (version==3 && entry.getKey().startsWith("sys_auth_factor.")) continue;
                    require(entry.getValue().equalsIgnoreCase(fields.get(entry.getKey())),"SCHEMA");
                }
                String identity = scalar(s,"SELECT SHA2(CONCAT(LOWER(server_id),':',db_name),256) FROM sys_installation WHERE id=1 AND server_id=@@server_uuid AND db_name=DATABASE()");
                require(!identity.isEmpty() && (identity.equalsIgnoreCase(env("EXPECTED_DB")) ||
                    (tracked && env("EXPECTED_DB").isEmpty() && scalar(s,"SELECT COUNT(*) FROM scaffold_project WHERE instance_id='"+env("INSTANCE_ID")+"'").equals("1"))),"OWNER");
                require("1".equals(scalar(s,"SELECT EXISTS(SELECT 1 FROM sys_role WHERE role_code='super_admin') AND EXISTS(SELECT 1 FROM sys_menu) AND EXISTS(SELECT 1 FROM sys_dict_type) AND EXISTS(SELECT 1 FROM sys_config)")),"DEFAULTS");
                if (fields.containsKey("scaffold_project.instance_id"))
                    require(env("INSTANCE_ID").equals(scalar(s,"SELECT instance_id FROM scaffold_project WHERE id=1")),"OWNER");
                if (tracked && version==3) require(scalar(s,"SELECT COUNT(*) FROM flyway_schema_history WHERE CAST(version AS UNSIGNED)>=4").equals("0"),"SCHEMA");
            } else require(env("EXPECTED_DB").isEmpty(),"OWNER");

            var config = Flyway.configure().dataSource(url,admin.getProperty("user"),admin.getProperty("password"))
                .locations("filesystem:scaffold-system/sql").cleanDisabled(true).baselineOnMigrate(false)
                .validateMigrationNaming(true).placeholderReplacement(false).ignoreMigrationPatterns(new String[0]);
            if (!tracked && !empty) config.baselineVersion(""+version).baselineDescription(baselineHash(version));
            var flyway = config.load();
            if (!tracked && !empty) {
                if (mode.equals("plan")) { System.out.println("BASELINE "+version); return; }
                require(mode.equals("upgrade"),"BACKUP");
                flyway.baseline();
            }
            if (tracked) {
                // 即使数据库中有更新版本，也不允许静默忽略。
                for (var m : flyway.info().all()) {
                    var state = m.getState().name();
                    require(!state.contains("FUTURE") && !state.contains("MISSING") && !state.contains("FAILED") && !state.equals("IGNORED"),"HISTORY");
                }
                var pending = flyway.info().pending();
                if (pending.length==0) { flyway.validate(); System.out.println("CURRENT"); return; }
                if (mode.equals("plan")) { System.out.println("UPGRADE "+pending[0].getVersion()); return; }
                require(mode.equals("upgrade"),"BACKUP");
            }
            if (mode.equals("plan")) { System.out.println("EMPTY"); return; }
            require(!empty || mode.equals("create"),"OWNER");
            if (empty) {
                // 为新项目写入独立编号。中途断开后只允许同一项目继续核对。
                s.execute("CREATE TABLE scaffold_project (id tinyint primary key,instance_id char(32) not null)");
                s.execute("INSERT INTO scaffold_project VALUES(1,'"+env("INSTANCE_ID")+"')");
                flyway = config.baselineVersion("0").baselineDescription("project").load();
                flyway.baseline();
            }
            flyway.migrate();
            flyway.validate();
            System.out.println("MIGRATED");
        }
    }

    static void run(String mode) throws Exception {
        String name=env("DB_NAME"), user=env("DB_USERNAME"), pass=env("DB_PASSWORD"), port=env("DB_PORT");
        require(name.matches("[a-zA-Z0-9_]{1,64}") && !Set.of("mysql","sys","information_schema","performance_schema").contains(name.toLowerCase(Locale.ROOT))
            && env("INSTANCE_ID").matches("[a-f0-9]{32}") && port.matches("[0-9]{1,5}"),"TARGET");
        var admin=new Properties();
        admin.setProperty("user",env("DB_ADMIN"));
        admin.setProperty("password",env("DB_ADMIN_PASSWORD"));
        String base="jdbc:mysql://127.0.0.1:"+port+"/", options="?connectTimeout=4000&allowPublicKeyRetrieval=true&useSSL=false";
        try (var server=DriverManager.getConnection(base+options,admin);var st=server.createStatement()) {
            require(scalar(st,"SELECT GET_LOCK('scaffold:"+name.substring(0,Math.min(50,name.length()))+"',1)").equals("1"),"BUSY");
            boolean exists=scalar(st,"SELECT COUNT(*) FROM information_schema.schemata WHERE schema_name='"+name+"'").equals("1");
            if (!exists) {
                require(env("EXPECTED_DB").isEmpty(),"OWNER");
                if (mode.equals("plan")) { System.out.println("NEW"); return; }
                require(mode.equals("create"),"OWNER");
                st.execute("CREATE DATABASE `"+name+"` CHARACTER SET utf8mb4");
            }
            String url=base+name+options;
            try (var db=DriverManager.getConnection(url,admin)) { migrate(db,url,admin,mode,name); }
            if (!mode.equals("plan") && env("EXPECTED_DB").isEmpty()) {
                require(user.matches("[a-z][a-z0-9_]{0,31}") && pass.matches("[A-Za-z0-9+/=!]{32,128}"),"ACCOUNT");
                String account="'"+user+"'@'localhost'";
                if ("0".equals(scalar(st,"SELECT COUNT(*) FROM mysql.user WHERE User='"+user+"'"))) {
                    st.execute("CREATE USER "+account+" IDENTIFIED BY '"+pass+"'");
                } else {
                    // 已存在的账号必须能用本项目密码登录，绝不重置他人密码。
                    try(var login=DriverManager.getConnection(base+options,user,pass);var check=login.createStatement()) {
                        require(scalar(check,"SELECT CURRENT_USER()").equals(user+"@localhost"),"ACCOUNT");
                    }
                }
                st.execute("GRANT SELECT, INSERT, UPDATE, DELETE ON `"+name.replace("_","\\_")+"`.* TO "+account);
            }
        }
    }
    public static void main(String[] args) {
        try { run(args[0]); }
        catch (SQLException e) { System.out.println("SQL "+e.getErrorCode()); }
        catch (IllegalStateException e) { System.out.println("STOP "+e.getMessage()); }
        catch (Exception e) { System.out.println("STOP MIGRATION"); }
    }
}
