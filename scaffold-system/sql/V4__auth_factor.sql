-- 验证器绑定独立保存。未绑定账号没有记录，升级不修改现有账号或已有登录。
CREATE TABLE IF NOT EXISTS sys_auth_factor (
    user_id BIGINT NOT NULL PRIMARY KEY COMMENT '绑定账号编号',
    revision CHAR(36) NOT NULL COMMENT '本次绑定编号，重新绑定后旧核验申请失效',
    sealed_secret VARCHAR(1024) NOT NULL COMMENT '服务端加密后的验证器密钥',
    recovery_hashes VARCHAR(1024) NOT NULL COMMENT '尚未使用的恢复码摘要，使用后删除对应项',
    last_step BIGINT NOT NULL COMMENT '最近已使用的动态码时间段，防止重复确认',
    create_by VARCHAR(64) DEFAULT NULL,
    update_by VARCHAR(64) DEFAULT NULL,
    create_time DATETIME DEFAULT CURRENT_TIMESTAMP,
    update_time DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='用户验证器绑定和一次性恢复码';
