package com.scaffold.system.mapper;

import org.apache.ibatis.annotations.*;

@Mapper
public interface FactorMapper {
    // 原有模板没有这张表。未升级且未配置验证器时保留原登录方式，不在应用启动时自动改表。
    @Select("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE() AND table_name='sys_auth_factor'")
    int installed();

    @Select("SELECT revision FROM sys_auth_factor WHERE user_id=#{id}")
    String revision(@Param("id") long id);

    record Binding(String revision, String sealed, String hashes, long lastStep) {}

    // 二次核验和移除共用行锁。同一个时间段的动态码或同一枚恢复码只能成功一次。
    @Select("SELECT revision, sealed_secret, recovery_hashes, last_step FROM sys_auth_factor WHERE user_id=#{id} FOR UPDATE")
    Binding lock(@Param("id") long id);

    @Insert("""
            INSERT INTO sys_auth_factor(user_id, revision, sealed_secret, recovery_hashes, last_step, create_by, update_by)
            VALUES(#{id}, #{binding.revision}, #{binding.sealed}, #{binding.hashes}, #{binding.lastStep}, #{operator}, #{operator})
            """)
    void bind(@Param("id") long id, @Param("binding") Binding binding, @Param("operator") String operator);

    @Update("""
            UPDATE sys_auth_factor SET last_step=#{step}, recovery_hashes=#{hashes}, update_by=#{operator}
            WHERE user_id=#{id}
            """)
    void consumed(@Param("id") long id, @Param("step") long step, @Param("hashes") String hashes, @Param("operator") String operator);

    @Delete("DELETE FROM sys_auth_factor WHERE user_id=#{id}")
    void remove(@Param("id") long id);
}
