package com.scaffold.system.controller;

import com.scaffold.common.domain.R;
import com.scaffold.framework.audit.OperLog;
import com.scaffold.framework.security.TokenStore;
import com.scaffold.system.service.AuthService;
import com.scaffold.system.service.ProfileService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.UUID;

/** 当前账号自助操作。身份由登录上下文决定，客户端不传目标用户编号。 */
@RestController
@RequestMapping("/api/auth/profile")
public class ProfileController {
    private final ProfileService profile;
    private final AuthService auth;

    public ProfileController(ProfileService profile, AuthService auth) {
        this.profile = profile;
        this.auth = auth;
    }

    public record Name(@NotBlank @Size(max = 64) String nickname) {}
    public record Avatar(@NotNull @Size(max = 196608) String data) {}
    public record Options(@NotNull Boolean popup, @NotNull Boolean banners, @NotNull Boolean moving, @NotNull Boolean badge) {}

    @GetMapping
    public R<ProfileService.Profile> get() {
        return R.success(profile.get());
    }

    @PutMapping("/name")
    @OperLog(module = "个人中心", action = "修改显示名称")
    public R<Void> rename(@Valid @RequestBody Name body) {
        profile.rename(body.nickname());
        return R.success(null);
    }

    // 空字符串表示移除头像，非空内容仅接受裁剪后的方图。
    @PutMapping("/avatar")
    public R<String> avatar(@Valid @RequestBody Avatar body) {
        return R.success(profile.avatar(body.data()));
    }

    @PutMapping("/preferences")
    public R<Void> preferences(@Valid @RequestBody Options body) {
        profile.preferences(new ProfileService.Preferences(body.popup(), body.banners(), body.moving(), body.badge()));
        return R.success(null);
    }

    @GetMapping("/devices")
    public R<List<TokenStore.Device>> devices() {
        return R.success(auth.devices());
    }

    @DeleteMapping("/devices/{id}")
    @OperLog(module = "个人中心", action = "退出其他登录")
    public R<Void> signOut(@PathVariable UUID id) {
        auth.signOutDevice(id);
        return R.success(null);
    }
}
