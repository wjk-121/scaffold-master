package com.scaffold.system.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.scaffold.common.exception.BusinessException;
import org.springframework.stereotype.Component;
import java.net.URI;
import java.net.http.*;
import java.time.Duration;
import java.util.Map;

/** 外部推送只走固定地址，设备标识放 JSON 正文，不拼到请求路径或错误消息里。 */
@Component
public class BarkGateway {
    private final ObjectMapper json;
    private final HttpClient client = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(3)).build();

    public BarkGateway(ObjectMapper json) {
        this.json = json;
    }

    public void send(String device, String message) {
        try {
            String payload = json.writeValueAsString(Map.of("device_key", device, "title", "账号安全", "body", message));
            HttpRequest request = HttpRequest.newBuilder(URI.create("https://api.day.app/push"))
                    .timeout(Duration.ofSeconds(6)).header("Content-Type", "application/json")
                    .POST(HttpRequest.BodyPublishers.ofString(payload)).build();
            HttpResponse<String> response = client.send(request, HttpResponse.BodyHandlers.ofString());
            if (response.statusCode() == 200 && json.readTree(response.body()).path("code").asInt() == 200) return;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } catch (java.io.IOException ignored) {
            // 不回显上游正文，避免设备标识出现在日志或前端。
        }
        throw new BusinessException("Bark 未确认接收，请检查设备标识和网络");
    }
}
