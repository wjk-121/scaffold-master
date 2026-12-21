package com.scaffold.system.service;

import com.scaffold.common.exception.BusinessException;
import com.scaffold.system.mapper.AuthMapper;
import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.stereotype.Service;

import javax.imageio.ImageIO;
import javax.imageio.stream.MemoryCacheImageInputStream;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.util.Base64;
import java.util.Map;

@Service
public class ProfileService {
    private final AuthService auth;
    private final AuthMapper mapper;
    private final StringRedisTemplate redis;

    public ProfileService(AuthService auth, AuthMapper mapper, StringRedisTemplate redis) {
        this.auth = auth;
        this.mapper = mapper;
        this.redis = redis;
    }

    // 四个偏好依次控制自动弹窗、横幅区域、滚动动画和铃铛角标。无记录时沿用原有全部开启的行为。
    public record Preferences(boolean popup, boolean banners, boolean moving, boolean badge) {}
    public record Profile(String number, String username, String nickname, String department, AuthMapper.Contact contact,
                          String avatar, Preferences preferences) {}

    private String key(Long userId) {
        return "scaffold:profile:" + userId;
    }

    public Profile get() {
        var user = auth.currentUserRow();
        var saved = redis.<String, String>opsForHash().entries(key(user.getId()));
        var prefs = new Preferences(!"false".equals(saved.get("popup")), !"false".equals(saved.get("banners")),
                !"false".equals(saved.get("moving")), !"false".equals(saved.get("badge")));
        // 现有账号编号转为字符串，避免浏览器把长数字四舍五入。仅在本人资料中返回完整联系方式。
        return new Profile(user.getId().toString(), user.getUsername(), user.getNickname(), user.getDeptName(),
                mapper.contact(user.getId()), saved.getOrDefault("avatar", ""), prefs);
    }

    public void rename(String value) {
        var user = auth.currentUserRow();
        String name = AccountRules.name(value, true);
        if (name.equals(user.getNickname())) return;
        if (mapper.renameSelf(user.getId(), name, user.getUsername()) != 1) throw new BusinessException("显示名称未保存，请重新打开资料");
    }

    // 局部更新避免另一个窗口改头像时覆盖已保存的通知偏好。
    public void preferences(Preferences value) {
        var user = auth.currentUserRow();
        redis.<String, String>opsForHash().putAll(key(user.getId()), Map.of(
                "popup", String.valueOf(value.popup()), "banners", String.valueOf(value.banners()),
                "moving", String.valueOf(value.moving()), "badge", String.valueOf(value.badge())));
    }

    public String avatar(String data) {
        String key = key(auth.currentUserRow().getId());
        if (data.isEmpty()) {
            redis.opsForHash().delete(key, "avatar");
            return "";
        }
        String result = normalize(data);
        redis.opsForHash().put(key, "avatar", result);
        return result;
    }

    // 浏览器只提交裁剪后的 256 像素方图。先检查格式和尺寸，再读像素重编码，原文件及附带信息不保存。
    private String normalize(String data) {
        String prefix = "data:image/jpeg;base64,";
        if (!data.startsWith(prefix)) throw new BusinessException("请重新裁剪头像");
        try (var input = new MemoryCacheImageInputStream(new ByteArrayInputStream(
                Base64.getDecoder().decode(data.substring(prefix.length()))))) {
            var reader = ImageIO.getImageReadersByFormatName("JPEG").next();
            try {
                reader.setInput(input, true, true);
                if (reader.getWidth(0) != 256 || reader.getHeight(0) != 256) throw new BusinessException("头像尺寸不正确");
                var output = new ByteArrayOutputStream();
                if (!ImageIO.write(reader.read(0), "jpeg", output)) throw new BusinessException("头像处理失败");
                return prefix + Base64.getEncoder().encodeToString(output.toByteArray());
            } finally {
                reader.dispose();
            }
        } catch (IOException | IllegalArgumentException e) {
            throw new BusinessException("无法读取头像，请更换图片");
        }
    }
}
