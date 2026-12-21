package com.scaffold.framework.security;

import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.stereotype.Service;
import com.scaffold.common.exception.BusinessException;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.UUID;
import java.awt.*;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.security.SecureRandom;
import java.util.Base64;
import javax.imageio.ImageIO;
import java.util.concurrent.TimeUnit;

@Service
public class CaptchaService {

    private static final SecureRandom RANDOM = new SecureRandom();
    private static final String KEY_PREFIX = "captcha:";
    private static final long EXPIRE_SECONDS = 300;
    private static final String CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

    private final StringRedisTemplate redisTemplate;

    public CaptchaService(StringRedisTemplate redisTemplate) {
        this.redisTemplate = redisTemplate;
    }

    public Map<String, String> generate() {
        String uuid = UUID.randomUUID().toString().replace("-", "");
        StringBuilder code = new StringBuilder(4);
        for (int i = 0; i < 4; i++) {
            code.append(CHARS.charAt(RANDOM.nextInt(CHARS.length())));
        }
        redisTemplate.opsForValue().set(KEY_PREFIX + uuid, code.toString(), EXPIRE_SECONDS, TimeUnit.SECONDS);
        Map<String, String> result = new LinkedHashMap<>();
        result.put("uuid", uuid);
        result.put("image", render(code.toString()));
        return result;
    }

    /** 返回 PNG。随机字符的答案只存在服务端，由 Redis 在核对时一次取走。 */
    private String render(String text) {
        BufferedImage image = new BufferedImage(232, 84, BufferedImage.TYPE_INT_RGB);
        Graphics2D g = image.createGraphics();
        try (ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON);
            g.setColor(new Color(229, 240, 251));
            g.fillRect(0, 0, 232, 84);
            g.setColor(new Color(163, 195, 225));
            g.setStroke(new BasicStroke(2));
            for (int i = 0; i < 7; i++) g.drawLine(0, RANDOM.nextInt(84), 232, RANDOM.nextInt(84));
            g.setFont(new Font(Font.SANS_SERIF, Font.BOLD, 53));
            for (int i = 0; i < text.length(); i++) {
                int x = 18 + 52 * i;
                double angle = (RANDOM.nextDouble() - .5) * .44;
                g.rotate(angle, x + 16, 42);
                g.setColor(new Color(23, 62 + RANDOM.nextInt(42), 131));
                g.drawString(text.substring(i, i + 1), x, 57 + RANDOM.nextInt(9));
                g.rotate(-angle, x + 16, 42);
            }
            ImageIO.write(image, "png", out);
            return "data:image/png;base64," + Base64.getEncoder().encodeToString(out.toByteArray());
        } catch (IOException ex) {
            throw new IllegalStateException("生成验证码图片失败", ex);
        } finally {
            g.dispose();
        }
    }

    public boolean verify(String uuid, String code) {
        // 仅接受四位英文或数字，避免无效格式进入验证码比较。
        if (uuid == null || code == null || !code.matches("[a-zA-Z0-9]{4}")) return false;
        String key = KEY_PREFIX + uuid;
        String stored = redisTemplate.opsForValue().getAndDelete(key);
        return stored != null && stored.equalsIgnoreCase(code);
    }

    // 交互题开始。按请求来源限制出题量，三种题型共用额度，普通字符题仍沿用原有入口。
    public PictureChallenge.Question challenge(String mode, String address) {
        String bucket = "human:issue:" + address + ":" + System.currentTimeMillis() / 60000;
        Long count = redisTemplate.opsForValue().increment(bucket);
        if (Long.valueOf(1).equals(count)) redisTemplate.expire(bucket, 90, TimeUnit.SECONDS);
        if (count == null || count > 60) throw new BusinessException("换题过于频繁，请稍后再试");
        String id = UUID.randomUUID().toString();
        var data = switch (mode) {
            case "slider" -> PictureChallenge.puzzle(id);
            case "select", "order" -> PictureChallenge.icons(id, mode.equals("order"));
            default -> throw new BusinessException("请选择可用的验证方式");
        };
        redisTemplate.opsForValue().set("human:question:" + id, data.expected(), 120, TimeUnit.SECONDS);
        return data.publicPart();
    }

    public String complete(UUID id, String answer, String purpose, String account) {
        // 无论对错只核验一次。拼图容差为原图 4 像素，图标题逐位比较格子编号。
        String stored = redisTemplate.opsForValue().getAndDelete("human:question:" + id);
        if (stored == null) throw new BusinessException("题目已过期，请换一题");
        String[] parts = stored.split(":", 2);
        boolean slider = parts[0].equals("slider");
        boolean correct = slider ? answer.matches("[0-9]{1,3}") && Math.abs(Integer.parseInt(answer) - Integer.parseInt(parts[1])) <= 4
                : parts[1].equals(answer);
        if (!correct) throw new BusinessException(slider ? "拼图没有对齐，已换新题" : "选择有误，请重新选择");
        String pass = "verified-" + UUID.randomUUID();
        redisTemplate.opsForValue().set("human:pass:" + pass, purpose + ":" + account, 90, TimeUnit.SECONDS);
        return pass;
    }

    // 交互题通过凭据只允许当前账号执行指定动作一次。不能当作密码、手机登录码或验证器动态码。
    public boolean verify(String uuid, String code, String purpose, String account) {
        if (uuid != null && uuid.startsWith("verified-")) {
            if (uuid.length() != 45 || !"PASS".equals(code)) return false;
            return (purpose + ":" + account).equals(redisTemplate.opsForValue().getAndDelete("human:pass:" + uuid));
        }
        return verify(uuid, code);
    }
    // 交互题结束
}
