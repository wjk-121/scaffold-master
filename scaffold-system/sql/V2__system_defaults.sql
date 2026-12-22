-- 只写入新系统启动要用的角色、菜单权限、字典和默认外观。业务表保持空白。
-- 内置角色不包含登录账号。首次管理员在本机页面创建，部门和岗位由管理员按需添加。
INSERT IGNORE INTO sys_role (id, role_name, role_code, data_scope, sort, status, builtin, remark, create_by, update_by)
VALUES
    (1, '超级管理员', 'super_admin', 'ALL', 1, 1, 1, '系统最高权限，不可删除', 'system', 'system');

INSERT IGNORE INTO sys_menu (id, parent_id, menu_name, menu_type, icon, path, component, permission, sort, visible, status, create_by, update_by)
VALUES
    (1, 0, '工作台', 'menu', 'dashboard', '/dashboard', 'dashboard/index', '', 1, 1, 1, 'system', 'system'),
    (100, 0, '系统管理', 'dir', 'gear', '/system', '', '', 2, 1, 1, 'system', 'system'),
    (101, 100, '用户管理', 'menu', 'users', '/system/user', 'system/user/index', 'system:user:list', 1, 1, 1, 'system', 'system'),
    (1011, 101, '新增用户', 'btn', '', '', '', 'system:user:add', 1, 1, 1, 'system', 'system'),
    (1012, 101, '编辑用户', 'btn', '', '', '', 'system:user:edit', 2, 1, 1, 'system', 'system'),
    (1013, 101, '删除用户', 'btn', '', '', '', 'system:user:remove', 3, 1, 1, 'system', 'system'),
    (1014, 101, '重置密码', 'btn', '', '', '', 'system:user:resetPwd', 4, 1, 1, 'system', 'system'),
    (102, 100, '角色管理', 'menu', 'role', '/system/role', 'system/role/index', 'system:role:list', 2, 1, 1, 'system', 'system'),
    (1021, 102, '新增角色', 'btn', '', '', '', 'system:role:add', 1, 1, 1, 'system', 'system'),
    (1022, 102, '编辑角色', 'btn', '', '', '', 'system:role:edit', 2, 1, 1, 'system', 'system'),
    (1023, 102, '删除角色', 'btn', '', '', '', 'system:role:remove', 3, 1, 1, 'system', 'system'),
    (103, 100, '菜单管理', 'menu', 'menu', '/system/menu', 'system/menu/index', 'system:menu:list', 3, 1, 1, 'system', 'system'),
    (1031, 103, '新增菜单', 'btn', '', '', '', 'system:menu:add', 1, 1, 1, 'system', 'system'),
    (1032, 103, '编辑菜单', 'btn', '', '', '', 'system:menu:edit', 2, 1, 1, 'system', 'system'),
    (1033, 103, '删除菜单', 'btn', '', '', '', 'system:menu:remove', 3, 1, 1, 'system', 'system'),
    (104, 100, '部门管理', 'menu', 'dept', '/system/dept', 'system/dept/index', 'system:dept:list', 4, 1, 1, 'system', 'system'),
    (1041, 104, '新增部门', 'btn', '', '', '', 'system:dept:add', 1, 1, 1, 'system', 'system'),
    (1042, 104, '编辑部门', 'btn', '', '', '', 'system:dept:edit', 2, 1, 1, 'system', 'system'),
    (1043, 104, '删除部门', 'btn', '', '', '', 'system:dept:remove', 3, 1, 1, 'system', 'system'),
    (105, 100, '岗位管理', 'menu', 'post', '/system/post', 'system/post/index', 'system:post:list', 5, 1, 1, 'system', 'system'),
    (1051, 105, '新增岗位', 'btn', '', '', '', 'system:post:add', 1, 1, 1, 'system', 'system'),
    (1052, 105, '编辑岗位', 'btn', '', '', '', 'system:post:edit', 2, 1, 1, 'system', 'system'),
    (1053, 105, '删除岗位', 'btn', '', '', '', 'system:post:remove', 3, 1, 1, 'system', 'system'),
    (106, 100, '字典管理', 'menu', 'dict', '/system/dict', 'system/dict/index', 'system:dict:list', 6, 1, 1, 'system', 'system'),
    (1061, 106, '新增字典', 'btn', '', '', '', 'system:dict:add', 1, 1, 1, 'system', 'system'),
    (1062, 106, '编辑字典', 'btn', '', '', '', 'system:dict:edit', 2, 1, 1, 'system', 'system'),
    (1063, 106, '删除字典', 'btn', '', '', '', 'system:dict:remove', 3, 1, 1, 'system', 'system'),
    (107, 100, '参数配置', 'menu', 'gear', '/system/config', 'system/config/index', 'system:config:list', 7, 1, 1, 'system', 'system'),
    (1071, 107, '新增参数', 'btn', '', '', '', 'system:config:add', 1, 1, 1, 'system', 'system'),
    (1072, 107, '编辑参数', 'btn', '', '', '', 'system:config:edit', 2, 1, 1, 'system', 'system'),
    (1073, 107, '删除参数', 'btn', '', '', '', 'system:config:remove', 3, 1, 1, 'system', 'system'),
    (200, 0, '系统监控', 'dir', 'log', '/monitor', '', '', 3, 1, 1, 'system', 'system'),
    (201, 200, '操作日志', 'menu', 'file', '/monitor/oper-log', 'monitor/operlog/index', 'monitor:operlog:list', 1, 1, 1, 'system', 'system'),
    (2011, 201, '清理操作日志', 'btn', '', '', '', 'monitor:operlog:remove', 1, 1, 1, 'system', 'system'),
    (202, 200, '登录日志', 'menu', 'lock', '/monitor/login-log', 'monitor/loginlog/index', 'monitor:loginlog:list', 2, 1, 1, 'system', 'system'),
    (2021, 202, '清理登录日志', 'btn', '', '', '', 'monitor:loginlog:remove', 1, 1, 1, 'system', 'system'),
    (300, 0, '系统工具', 'dir', 'tool', '/tool', '', '', 4, 1, 1, 'system', 'system'),
    (301, 300, '代码生成', 'menu', 'command', '/tool/generator', 'tool/gen/index', 'tool:gen:list', 1, 1, 1, 'system', 'system');

-- 首次安装时把全部菜单授予内置超级管理员角色。后续新建角色由管理员自行授权。
INSERT IGNORE INTO sys_role_menu (role_id, menu_id)
SELECT 1, id FROM sys_menu;

INSERT IGNORE INTO sys_dict_type (id, dict_name, dict_type, status, remark, create_by, update_by)
VALUES
    (1, '用户性别', 'sys_user_sex', 1, '用户性别列表', 'system', 'system'),
    (2, '系统开关', 'sys_normal_disable', 1, '系统正常 / 停用状态', 'system', 'system'),
    (3, '是否', 'sys_yes_no', 1, '通用是 / 否选项', 'system', 'system');

INSERT IGNORE INTO sys_dict_data (id, dict_type, dict_label, dict_value, sort, status, tone, is_default, create_by, update_by)
VALUES
    (1, 'sys_user_sex', '男', '0', 1, 1, 'info', 1, 'system', 'system'),
    (2, 'sys_user_sex', '女', '1', 2, 1, 'purple', 0, 'system', 'system'),
    (3, 'sys_user_sex', '未知', '2', 3, 1, 'neutral', 0, 'system', 'system'),
    (4, 'sys_normal_disable', '正常', '1', 1, 1, 'ok', 1, 'system', 'system'),
    (5, 'sys_normal_disable', '停用', '0', 2, 1, 'danger', 0, 'system', 'system'),
    (6, 'sys_yes_no', '是', 'Y', 1, 1, 'ok', 1, 'system', 'system'),
    (7, 'sys_yes_no', '否', 'N', 2, 1, 'neutral', 0, 'system', 'system');

INSERT IGNORE INTO sys_config (id, config_name, config_key, config_value, config_type, builtin, remark, create_by, update_by)
VALUES
    (3, '主框架-默认外观', 'sys.index.appearance', 'light', 'N', 0, '可选 light / dark / auto', 'system', 'system');

-- 代码生成配置初始为空，按需导入当前数据库的真实表。
