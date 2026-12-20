package com.scaffold.system.service;

import com.scaffold.common.exception.BusinessException;
import com.scaffold.common.validation.FormText;

/** 登录、初始化、用户管理共用这些规则。校验失败只返回说明，不回显密码或联系方式。 */
public final class AccountRules {
    private AccountRules() {}

    private static final String MOBILE = "1[3-9][0-9][ -]?[0-9]{4}[ -]?[0-9]{4}";
    private static final String MAIL_PART = "[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?";

    // 当前密码仅用于确认身份。沿用旧长度，仍然拒绝空白和控制字符。
    public static String currentPassword(String value) {
        if (value == null || value.isEmpty() || value.codePoints().anyMatch(c ->
                Character.isWhitespace(c) || Character.isSpaceChar(c) || FormText.hidden(c))) {
            throw new BusinessException("请检查当前密码，不能包含空白或控制字符");
        }
        return value;
    }

    public static String password(String value) {
        int count = value == null ? 0 : value.codePointCount(0, value.length());
        if (count < 8 || count > 16) {
            throw new BusinessException("密码需为 8–16 个字符，不能包含空白或控制字符");
        }
        return currentPassword(value);
    }

    // 先看原文里有没有控制字符，再处理复制时带进来的首尾空格。
    private static String clean(String input) {
        if (input == null) return "";
        if (input.codePoints().anyMatch(FormText::hidden)) throw new BusinessException("请移除不可见的控制字符");
        return input.strip();
    }

    // 首次开通使用真实姓名。人员列表的显示名还允许数字和下划线，兼容带编号的同名人员。
    public static String name(String value, boolean display) {
        String raw = clean(value);
        FormText.check(raw, "姓名", 64, false);
        String word = display ? "[\\p{L}\\p{N}][\\p{L}\\p{M}\\p{N}]*" : "\\p{L}[\\p{L}\\p{M}]*";
        String separator = display ? "[ ·•・.'’_-]" : "[ ·•・.'’-]";
        if (!raw.matches(word + "(?:" + separator + word + ")*")) throw new BusinessException("请检查姓名格式");
        return raw;
    }

    public static String mobile(String value) {
        String raw = clean(value);
        if (!raw.matches(MOBILE)) throw new BusinessException("请输入有效的 11 位手机号");
        return raw.replace(" ", "").replace("-", "");
    }

    // 部门可填座机和分机，账号绑定只认手机号。
    public static String contactPhone(String value) {
        if (value == null) return null;
        String raw = clean(value);
        if (raw.isEmpty() || raw.matches(MOBILE) || raw.matches("(?:0[0-9]{2,3}[ -]?)?[1-9][0-9]{6,7}(?:-[0-9]{1,6})?")) return raw;
        throw new BusinessException("请填写手机号或座机，如 010-12345678");
    }

    // 未填写时允许清空部门邮箱，省略时继续沿用原记录。
    public static String optionalEmail(String value) {
        return value == null || value.isEmpty() ? value : email(value);
    }

    public static String email(String value) {
        String raw = clean(value);
        FormText.check(raw, "邮箱", 128, false);
        if (raw.indexOf('@') > 64 || !raw.matches("[a-zA-Z0-9_+%-]+(?:\\.[a-zA-Z0-9_+%-]+)*@" + MAIL_PART + "(?:\\." + MAIL_PART + ")+")) {
            throw new BusinessException("请检查工作邮箱");
        }
        return raw;
    }

    // 新建用户名与登录使用相同的字符范围，保留含短横线的普通账号。
    public static String username(String value) {
        String id = clean(value);
        FormText.check(id, "登录账号", 64, false);
        if (!id.matches("[\\p{L}0-9_.-]+") || id.codePoints().noneMatch(Character::isLetterOrDigit)) {
            throw new BusinessException("账号仅支持文字、数字、点、下划线和短横线");
        }
        if (id.matches("[0-9-]+") && (id.length() == 11 || id.contains("-")) && !id.matches("1[3-9][0-9]{9}")) {
            throw new BusinessException("请输入有效的 11 位手机号");
        }
        return id;
    }

    public static String account(String input) {
        String raw = clean(input);
        if (raw.contains("@")) return email(raw);
        if (raw.matches("[0-9 -]+") && (raw.contains(" ") || raw.contains("-"))) return mobile(raw);
        return username(raw);
    }
}
