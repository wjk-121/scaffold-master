package com.scaffold.system.controller;

import com.scaffold.common.domain.R;
import com.scaffold.system.domain.vo.LoginResponse;
import com.scaffold.system.service.AuthService;
import com.scaffold.system.service.FactorService;
import com.scaffold.framework.security.JwtService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.UUID;

@RestController
@RequestMapping("/api/auth/factor")
public class FactorController {
    private final FactorService factors;
    private final AuthService auth;

    public FactorController(FactorService factors, AuthService auth) {
        this.factors = factors;
        this.auth = auth;
    }

    public record Start(@NotBlank @Size(max=128) String password) {}
    public record Check(@NotNull UUID id, @NotBlank @Size(max=40) String code) {}
    public record Enable(@NotNull UUID id, boolean saved) {}
    public record Remove(@NotBlank @Size(max=128) String password, @NotBlank @Size(max=40) String code) {}

    // 唯一允许登录前访问的验证器接口。仅接收第一步登录取得的临时申请和本次验证码。
    @PostMapping("/login")
    public R<LoginResponse> login(@Valid @RequestBody Check body) {
        return R.success(auth.verifyFactor(body.id().toString(), body.code().strip()));
    }

    @GetMapping
    public R<FactorService.State> state() {
        return R.success(factors.state(auth.currentLogin().userId()));
    }

    @PostMapping("/start")
    public R<FactorService.Setup> start(@Valid @RequestBody Start body) {
        return R.success(factors.start(auth.verifyCurrent(body.password()), auth.currentLogin().loginId()));
    }

    @PostMapping("/check")
    public R<List<String>> check(@Valid @RequestBody Check body) {
        JwtService.Identity account = auth.currentLogin();
        return R.success(factors.check(account.userId(), account.loginId(), body.id().toString(), body.code()));
    }

    @PostMapping("/enable")
    public R<Void> enable(@Valid @RequestBody Enable body) {
        var account = auth.currentLogin();
        factors.enable(account.userId(), account.username(), account.loginId(), body.id().toString(), body.saved());
        return R.success(null);
    }

    @DeleteMapping("/setup/{id}")
    public R<Void> cancel(@PathVariable UUID id) {
        var account = auth.currentLogin();
        factors.cancel(account.userId(), account.loginId(), id.toString());
        return R.success(null);
    }

    @PostMapping("/remove")
    public R<Void> remove(@Valid @RequestBody Remove body) {
        factors.remove(auth.verifyCurrent(body.password()), body.code().strip());
        return R.success(null);
    }
}
