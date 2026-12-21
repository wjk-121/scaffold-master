package com.scaffold.framework.security;

import javax.imageio.ImageIO;
import java.awt.*;
import java.awt.geom.*;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Base64;
import java.util.Collections;
import java.util.List;

/** 服务端绘制拼图和九宫格。只把 publicPart 返回页面，答案只交给验证码服务。 */
public final class PictureChallenge {
    private static final SecureRandom RANDOM = new SecureRandom();
    private static final String[] LABELS = {"圆形", "三角形", "正方形", "星星", "爱心", "菱形", "加号", "月亮", "六边形"};
    public record Question(String id, String mode, String prompt, String image, String piece) {}
    record Generated(Question publicPart, String expected) {}

    private static String png(BufferedImage source) {
        try (var out = new ByteArrayOutputStream()) {
            ImageIO.write(source, "png", out);
            return "data:image/png;base64," + Base64.getEncoder().encodeToString(out.toByteArray());
        } catch (IOException error) {
            throw new IllegalStateException("生成验证图片失败", error);
        }
    }

    // 拼图开始。背景和图块坐标都按 320 × 160 绘制，浏览器只需要按比例缩放。
    static Generated puzzle(String id) {
        var scene = new BufferedImage(320, 160, BufferedImage.TYPE_INT_RGB);
        var piece = new BufferedImage(48, 160, BufferedImage.TYPE_INT_ARGB);
        Graphics2D g = scene.createGraphics();
        Graphics2D p = piece.createGraphics();
        int x = 56 + RANDOM.nextInt(216);
        int y = 18 + RANDOM.nextInt(90);
        try {
            g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON);
            g.setPaint(new GradientPaint(0, 0, new Color(0x9acafa), 0, 160, new Color(0xffe6b8)));
            g.fillRect(0, 0, 320, 160);
            g.setColor(new Color(0xfff6da));
            g.fillOval(40 + RANDOM.nextInt(210), 16, 42, 42);
            for (int layer = 0; layer < 3; layer++) {
                g.setColor(new Color(100 - 27 * layer, 162 - 19 * layer, 186 - 19 * layer));
                Path2D hills = new Path2D.Double();
                hills.moveTo(0, 160);
                for (int n = 0; n <= 8; n++) hills.lineTo(40 * n, 30 + 33 * layer + RANDOM.nextInt(55));
                hills.lineTo(320, 160);
                g.fill(hills);
            }
            // 把原图的对应像素裁成独立透明图块。图片中只留轮廓，不把横坐标写进响应。
            Area shape = new Area(new RoundRectangle2D.Double(2, y, 36, 36, 7, 7));
            shape.add(new Area(new Ellipse2D.Double(13, y - 7, 14, 14)));
            shape.add(new Area(new Ellipse2D.Double(31, y + 11, 14, 14)));
            shape.subtract(new Area(new Ellipse2D.Double(-5, y + 11, 14, 14)));
            p.setClip(shape);
            p.drawImage(scene, -x, 0, null);
            p.setClip(null);
            p.setColor(Color.WHITE);
            p.setStroke(new BasicStroke(2));
            p.draw(shape);
            g.translate(x, 0);
            g.setColor(new Color(15, 35, 58, 170));
            g.fill(shape);
            g.setColor(Color.WHITE);
            g.draw(shape);
        } finally { g.dispose(); p.dispose(); }
        return new Generated(new Question(id, "slider", "将拼图移到缺口处", png(scene), png(piece)), "slider:" + x);
    }
    // 拼图结束

    // 图标开始。用几何图形绘制，不依赖服务器是否安装中文或图标字体。
    private static Shape symbol(int kind) {
        if (kind == 0) return new Ellipse2D.Double(-23, -23, 46, 46);
        if (kind == 2) return new RoundRectangle2D.Double(-21, -21, 42, 42, 5, 5);
        if (kind == 4) {
            Path2D heart = new Path2D.Double();
            heart.moveTo(0, 22);
            heart.curveTo(-52, -12, -12, -36, 0, -14);
            heart.curveTo(12, -36, 52, -12, 0, 22);
            return heart;
        }
        if (kind == 6) {
            Area plus = new Area(new Rectangle(-7, -24, 14, 48));
            plus.add(new Area(new Rectangle(-24, -7, 48, 14)));
            return plus;
        }
        if (kind == 7) {
            Area moon = new Area(new Ellipse2D.Double(-22, -24, 48, 48));
            moon.subtract(new Area(new Ellipse2D.Double(-6, -30, 42, 42)));
            return moon;
        }
        int count = switch (kind) { case 1 -> 3; case 3 -> 10; case 5 -> 4; default -> 6; };
        Polygon result = new Polygon();
        for (int i = 0; i < count; i++) {
            double angle = i * Math.PI * 2 / count;
            int radius = count == 10 && i % 2 == 1 ? 12 : 26;
            result.addPoint((int)(Math.sin(angle) * radius), (int)(-Math.cos(angle) * radius));
        }
        return result;
    }

    static Generated icons(String id, boolean ordered) {
        List<Integer> cells = new ArrayList<>();
        for (int i = 0; i < LABELS.length; i++) cells.add(i);
        Collections.shuffle(cells, RANDOM);
        var targets = new ArrayList<>(cells.subList(0, 3));
        String prompt;
        if (ordered) {
            prompt = "依次点选 " + String.join(" → ", targets.stream().map(n -> LABELS[n]).toList());
        } else {
            int target = targets.get(0);
            int total = 2 + RANDOM.nextInt(3);
            for (int i = 1; i < total; i++) cells.set(i, target);
            prompt = "选出所有" + LABELS[target];
        }
        Collections.shuffle(cells, RANDOM);
        StringBuilder answer = new StringBuilder();
        if (ordered) targets.forEach(target -> answer.append(cells.indexOf(target)));
        else for (int i = 0; i < 9; i++) if (cells.get(i).equals(targets.get(0))) answer.append(i);
        var grid = new BufferedImage(288, 288, BufferedImage.TYPE_INT_RGB);
        Graphics2D g = grid.createGraphics();
        try {
            g.setColor(new Color(0xe9f2fa));
            g.fillRect(0, 0, 288, 288);
            g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON);
            for (int i = 0; i < 9; i++) {
                g.setColor(new Color(35, 77 + RANDOM.nextInt(50), 158));
                int x = 44 + 96 * (i % 3) + RANDOM.nextInt(9);
                int y = 44 + 96 * (i / 3) + RANDOM.nextInt(9);
                g.fill(AffineTransform.getTranslateInstance(x, y).createTransformedShape(symbol(cells.get(i))));
            }
        } finally { g.dispose(); }
        String mode = ordered ? "order" : "select";
        return new Generated(new Question(id, mode, prompt, png(grid), ""), mode + ":" + answer);
    }
    // 图标结束
}
