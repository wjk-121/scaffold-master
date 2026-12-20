package com.scaffold.common.validation;

import com.scaffold.common.exception.BusinessException;

/** 通用的文本检查。先检查原文，再由业务决定是否清理首尾空格，避免误把非法内容当成空值。 */
public final class FormText {
    private FormText() {}

    // 跨模块使用同一种字符计数方式。例如一个表情可能占两个 Java 字符位置，但只算一个字符。
    public static void check(String value, String label, int max, boolean multiline) {
        if (value == null) return;
        if (value.codePointCount(0, value.length()) > max) {
            throw new BusinessException(label + "最多 " + max + " 个字符");
        }
        if (value.codePoints().anyMatch(c -> hidden(c) && !(multiline && (c == '\n' || c == '\r' || c == '\t')))) {
            throw new BusinessException(label + "不能包含不可见的控制字符");
        }
    }

    // 不拦截普通标点和组合表情。仅拒绝控制字符、孤立的代理字符以及易误贴的不可见分隔符。
    public static boolean hidden(int c) {
        return Character.isISOControl(c) || Character.getType(c) == Character.SURROGATE
                || c == 0x200B || c == 0x200E || c == 0x200F || (c >= 0x2028 && c <= 0x202E)
                || c == 0x2060 || (c >= 0x2066 && c <= 0x2069) || c == 0xFEFF;
    }
}
