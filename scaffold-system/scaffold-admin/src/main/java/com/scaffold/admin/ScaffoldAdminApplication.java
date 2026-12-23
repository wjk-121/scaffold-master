package com.scaffold.admin;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.mybatis.spring.annotation.MapperScan;

@MapperScan({
        "com.scaffold.system.mapper",
        "com.scaffold.generator.mapper"
})
@SpringBootApplication(scanBasePackages = "com.scaffold")
public class ScaffoldAdminApplication {

    public static void main(String[] args) {
        var application = SpringApplication.run(ScaffoldAdminApplication.class, args);
        // 只有本机启动器创建的进程才读取独立管道。IDE 和普通命令行启动保持原行为。
        // 收到停止指令或管理窗口退出时交给 Spring 收尾，避免直接结束进程损坏正在处理的请求。
        if (System.getProperty("scaffold.launch", "").matches("[a-f0-9]{32}")) {
            var control = new Thread(() -> {
                try (var reader = new java.io.BufferedReader(new java.io.InputStreamReader(System.in))) {
                    String line;
                    while ((line = reader.readLine()) != null && !"stop".equals(line)) {
                        // 不执行管道中的其他输入。
                    }
                } catch (java.io.IOException ignored) {
                    // 管理进程意外消失后管道也会断开，同样正常关闭。
                } finally {
                    application.close();
                }
            }, "local-launch-control");
            control.setDaemon(true);
            control.start();
        }
    }
}
