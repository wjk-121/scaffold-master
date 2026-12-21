package com.scaffold.system.controller;

import com.scaffold.common.domain.R;
import com.scaffold.common.exception.BusinessException;
import com.scaffold.framework.audit.OperLog;
import com.scaffold.framework.security.CaptchaService;
import com.scaffold.system.domain.dto.ChangePasswordRequest;
import com.scaffold.system.domain.dto.LoginRequest;
import com.scaffold.system.domain.vo.CurrentUserResponse;
import com.scaffold.system.domain.vo.LoginResponse;
import com.scaffold.system.service.AuthService;
import jakarta.validation.Valid;
import com.scaffold.framework.security.PictureChallenge;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.constraints.*;
import org.springframework.web.bind.annotation.RequestParam;
import java.util.UUID;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.Map;

@RestController
@RequestMapping("/api/auth")
public class AuthController {

    private final AuthService authService;
    private final CaptchaService captchaService;

    public AuthController(AuthService authService, CaptchaService captchaService) {
        this.authService = authService;
        this.captchaService = captchaService;
    }

    @GetMapping("/captcha")
    public R<Map<String, String>> captcha() {
        return R.success(captchaService.generate());
    }

    // 原字符验证码继续使用 /captcha。交互题独立出题和核对，返回值仅用于下一次指定操作。
    @GetMapping("/challenge")
    public R<PictureChallenge.Question> question(@RequestParam String mode, HttpServletRequest request) {
        return R.success(captchaService.challenge(mode, request.getRemoteAddr()));
    }

    public record Reply(@NotNull UUID id, @NotBlank @Size(max=9) String answer,
                        @NotNull @Pattern(regexp="password|bark") String purpose, @NotBlank @Size(max=128) String username) {}

    @PostMapping("/challenge")
    public R<String> verify(@Valid @RequestBody Reply reply) {
        return R.success(captchaService.complete(reply.id(), reply.answer(), reply.purpose(), reply.username()));
    }

    @PostMapping("/login")
    public R<LoginResponse> login(@Valid @RequestBody LoginRequest request) {
        if (!captchaService.verify(request.getCaptchaUuid(), request.getCaptcha(), "password", request.getUsername())) {
            throw new BusinessException("验证码错误或已过期");
        }
        return R.success(authService.login(request));
    }

    @PostMapping("/logout")
    public R<Void> logout() {
        authService.logout();
        return R.success(null);
    }

    @GetMapping("/me")
    public R<CurrentUserResponse> me() {
        return R.success(authService.currentUser());
    }

    @GetMapping("/routes")
    public R<Map<String, Object>> routes() {
        return R.success(authService.routes());
    }

    @PutMapping("/password")
    @OperLog(module = "账号安全", action = "修改密码")
    public R<Void> changePassword(@Valid @RequestBody ChangePasswordRequest request) {
        authService.changePassword(request);
        return R.success(null);
    }
}
