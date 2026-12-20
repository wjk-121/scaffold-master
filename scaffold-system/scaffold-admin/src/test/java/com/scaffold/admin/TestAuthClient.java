package com.scaffold.admin;

import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.core.ParameterizedTypeReference;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;

import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

abstract class TestAuthClient {
    // 在独立测试环境读取本次生成的题目，线上接口始终只对外提供图片。
    @org.springframework.beans.factory.annotation.Autowired
    private org.springframework.data.redis.core.StringRedisTemplate captchaStore;


    private static final ParameterizedTypeReference<Map<String, Object>> MAP_TYPE = new ParameterizedTypeReference<>() {
    };

    protected String loginTestUser(TestRestTemplate restTemplate, String username, String password) {
        ResponseEntity<Map<String, Object>> response = loginResponse(restTemplate, username, password);

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.OK);
        Map<String, Object> data = dataOf(response.getBody());
        assertThat(data).containsKeys("token", "expiresIn");
        return (String) data.get("token");
    }

    protected ResponseEntity<Map<String, Object>> loginResponse(TestRestTemplate restTemplate, String username, String password) {
        Map<String, Object> captcha = dataOf(restTemplate.exchange(
                "/api/auth/captcha",
                HttpMethod.GET,
                HttpEntity.EMPTY,
                MAP_TYPE
        ).getBody());

        assertThat(captcha).containsKeys("uuid", "image").doesNotContainKey("code");
        String answer = captchaStore.opsForValue().get("captcha:" + captcha.get("uuid"));
        assertThat(answer).isNotBlank();
        return restTemplate.exchange(
                "/api/auth/login",
                HttpMethod.POST,
                new HttpEntity<>(Map.of(
                        "username", username,
                        "password", password,
                        "captcha", answer,
                        "captchaUuid", captcha.get("uuid")
                )),
                MAP_TYPE
        );
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> dataOf(Map<String, Object> body) {
        assertThat(body).containsEntry("code", 200);
        return (Map<String, Object>) body.get("data");
    }
}
