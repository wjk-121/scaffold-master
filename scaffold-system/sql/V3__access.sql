-- 只在安装时执行。记录数据库名称、MySQL 实例和唯一管理员，重跑时不能覆盖原记录。
CREATE TABLE IF NOT EXISTS sys_installation (
    id TINYINT NOT NULL PRIMARY KEY COMMENT '固定为 1，创建管理员时锁定这一行',
    db_name VARCHAR(64) NOT NULL COMMENT '安装时选定的数据库',
    server_id VARCHAR(64) NOT NULL COMMENT '安装时的 MySQL 实例标识',
    owner_id BIGINT DEFAULT NULL COMMENT '首次创建或升级时核实的管理员编号',
    create_by VARCHAR(64) DEFAULT 'system',
    update_by VARCHAR(64) DEFAULT 'system',
    create_time DATETIME DEFAULT CURRENT_TIMESTAMP,
    update_time DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='本套系统的安装记录';

-- 旧库仅登记已有的唯一超管。账号缺角色、存在多个超管时交给服务端拒绝，不主动清理。
INSERT IGNORE INTO sys_installation (id, db_name, server_id, owner_id)
SELECT 1, DATABASE(), @@server_uuid, IF(COUNT(*) = 1, MIN(ur.user_id), NULL)
FROM sys_user_role ur JOIN sys_role r ON r.id = ur.role_id AND r.role_code = 'super_admin'
JOIN sys_user u ON u.id = ur.user_id;

-- 独立保管每个用户的推送配置，普通用户列表和导出不读取此表。
CREATE TABLE IF NOT EXISTS sys_bark_binding (
    user_id BIGINT NOT NULL PRIMARY KEY COMMENT '绑定者的用户编号',
    sealed_key VARCHAR(1024) NOT NULL COMMENT '使用服务端密钥加密的设备标识',
    key_hint VARCHAR(16) NOT NULL COMMENT '页面可见的末四位',
    create_by VARCHAR(64) DEFAULT NULL,
    update_by VARCHAR(64) DEFAULT NULL,
    create_time DATETIME DEFAULT CURRENT_TIMESTAMP,
    update_time DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='个人 Bark 推送设置';
