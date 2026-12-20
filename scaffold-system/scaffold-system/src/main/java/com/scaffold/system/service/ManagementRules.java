package com.scaffold.system.service;

import com.scaffold.common.exception.BusinessException;
import com.scaffold.common.validation.FormText;
import com.scaffold.system.domain.dto.*;

/** 新增与修改共用。局部更新只校验提交的项，不因没提供其他字段而覆盖原值。 */
final class ManagementRules {
    private ManagementRules() {}

    // 名称允许业务常用的分隔符和括号。备注可以换行，参数、字典内容保留正常标点。
    private static void title(String value, String label) {
        if (value == null) return;
        FormText.check(value, label, 100, false);
        if (!value.matches("[\\p{L}\\p{M}\\p{N} ()（）【】\\[\\]·&+._/、，,：:—-]+")
                || !value.matches(".*[\\p{L}\\p{N}].*")) {
            throw new BusinessException(label + "请用文字、数字和常用分隔符");
        }
    }

    private static void code(String value, String label, int max, String format) {
        if (value == null) return;
        FormText.check(value, label, max, false);
        if (!value.matches(format)) throw new BusinessException("请检查" + label + "格式");
    }

    private static void content(String value, String label, int max) {
        if (value == null) return;
        FormText.check(value, label, max, false);
        if (value.isBlank()) throw new BusinessException(label + "不能为空");
    }

    private static void common(Integer sort, String remark) {
        if (sort != null && sort < 0) throw new BusinessException("排序须为非负整数");
        FormText.check(remark, "备注", 200, true);
    }

    // 角色和字典使用小写编码，岗位编码保留大写和短横线。
    static void check(PostWriteRequest row) {
        title(row.getPostName(), "岗位名称");
        code(row.getPostCode(), "岗位编码", 64, "[A-Za-z][\\w-]*");
        common(row.getSort(), row.getRemark());
    }

    static void check(RoleWriteRequest row) {
        title(row.getName(), "角色名称");
        code(row.getCode(), "角色编码", 64, "[a-z][a-z0-9_]*");
        common(row.getSort(), row.getRemark());
    }

    static void check(DeptWriteRequest row) {
        title(row.getName(), "部门名称");
        FormText.check(row.getLeader(), "负责人", 64, false);
        common(row.getSort(), null);
    }

    // 按钮没有路由和组件，目录没有组件。修改排序或状态时不要求客户端重新提供整条菜单。
    static void checkMenu(MenuWriteRequest row, boolean creating) {
        title(row.getName(), "菜单名称");
        String type = row.getType() == null && creating ? "menu" : row.getType();
        code(type, "菜单类型", 16, "dir|menu|btn");
        FormText.check(row.getIcon(), "图标", 64, false);
        boolean needsRoute = "dir".equals(type) || "menu".equals(type);
        menuPart(row.getPath(), "路由路径", 200, "/(?:[\\w-]+(?:/[\\w-]+)*)?", needsRoute, creating);
        menuPart(row.getComponent(), "组件路径", 200, "[\\w-]+(?:/[\\w-]+)*(?:\\.vue)?", "menu".equals(type), creating);
        menuPart(row.getPermission(), "权限标识", 128, "[a-zA-Z][\\w-]*(?::[\\w-]+)+", "btn".equals(type), creating);
        common(row.getSort(), null);
    }

    private static void menuPart(String raw, String label, int max, String format, boolean required, boolean creating) {
        if (raw == null && !creating) return;
        if (raw == null || raw.isEmpty()) {
            if (required) throw new BusinessException(label + "不能为空");
            return;
        }
        code(raw, label, max, format);
    }

    static void check(DictTypeWriteRequest row) {
        title(row.getDictName(), "字典名称");
        code(row.getDictType(), "字典类型", 100, "[a-z][a-z0-9_]*");
        common(null, row.getRemark());
    }

    static void check(DictDataWriteRequest row) {
        code(row.getDictType(), "字典类型", 100, "[a-z][a-z0-9_]*");
        content(row.getLabel(), "字典标签", 100);
        content(row.getValue(), "字典键值", 100);
        common(row.getSort(), row.getRemark());
    }

    static void check(ConfigWriteRequest row) {
        title(row.getName(), "参数名称");
        code(row.getKey(), "参数键名", 100, "[A-Za-z][\\w-]*(?:\\.[\\w-]+)*");
        content(row.getValue(), "参数值", 500);
        common(null, row.getRemark());
    }
}
