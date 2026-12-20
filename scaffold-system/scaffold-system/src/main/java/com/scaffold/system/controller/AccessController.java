package com.scaffold.system.controller;

import com.scaffold.common.domain.R;
import com.scaffold.system.domain.vo.LoginResponse;
import com.scaffold.system.service.BarkService;
import com.scaffold.system.service.HostAccess;
import com.scaffold.system.service.InstallationService;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import org.springframework.web.bind.annotation.*;
import java.util.Map;

@RestController
@RequestMapping("/api/auth")
public class AccessController {
    private final InstallationService setup;
    private final BarkService bark;

    public AccessController(InstallationService setup, BarkService bark) {
        this.setup = setup;
        this.bark = bark;
    }

    // 首次设置只返回三个状态，数据库信息、管理员身份和设备标识均不向访客公开。
    @GetMapping("/setup")
    public R<Map<String, Boolean>> state(HttpServletRequest request) {
        return R.success(Map.of("ready", setup.ready(), "local", HostAccess.local(request), "bark", bark.enabled()));
    }

    public record Owner(@NotBlank String name, @NotBlank String phone, @NotBlank String password, @NotBlank String confirmation) {}

    @PostMapping("/setup")
    public R<Void> initialize(HttpServletRequest request, @Valid @RequestBody Owner body) {
        HostAccess.requireLocal(request);
        setup.initialize(body.name(), body.phone(), body.password(), body.confirmation());
        return R.success(null);
    }

    // Bark 留出独立的申请和登录入口，图形验证码不充当登录凭据。
    public record Challenge(@NotBlank @Size(max=128) String username, @NotBlank String captchaUuid, @NotBlank String captcha) {}
    public record AccessCode(@NotBlank @Size(max=128) String username, @NotBlank String code) {}
    public record Settings(@NotBlank String action, @NotBlank String password, @Size(max=256) String key) {}

    @PostMapping("/bark/code")
    public R<Void> send(@Valid @RequestBody Challenge body) {
        bark.send(body.username(), body.captchaUuid(), body.captcha());
        return R.success(null);
    }

    @PostMapping("/bark/login")
    public R<LoginResponse> login(@Valid @RequestBody AccessCode body) {
        return R.success(bark.login(body.username(), body.code()));
    }

    @GetMapping("/bark")
    public R<Map<String, Object>> settings(HttpServletRequest request) {
        return R.success(bark.settings(HostAccess.local(request)));
    }

    @PutMapping("/bark")
    public R<Map<String, Object>> change(HttpServletRequest request, @Valid @RequestBody Settings body) {
        HostAccess.requireLocal(request);
        bark.change(body.password(), body.action(), body.key());
        return settings(request);
    }
}
