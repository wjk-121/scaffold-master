package com.scaffold.system.mapper;

import org.apache.ibatis.annotations.*;

@Mapper
public interface BarkMapper {
    @Select("SELECT key_hint FROM sys_bark_binding WHERE user_id=#{id}")
    String hint(long id);

    @Select("SELECT sealed_key FROM sys_bark_binding WHERE user_id=#{id}")
    String sealed(long id);

    @Insert("""
            INSERT INTO sys_bark_binding(user_id, sealed_key, key_hint, create_by, update_by)
            VALUES(#{id}, #{sealed}, #{hint}, #{actor}, #{actor})
            ON DUPLICATE KEY UPDATE sealed_key=#{sealed}, key_hint=#{hint}, update_by=#{actor}
            """)
    void save(@Param("id") long id, @Param("sealed") String sealed, @Param("hint") String hint, @Param("actor") String actor);

    @Delete("DELETE FROM sys_bark_binding WHERE user_id=#{id}")
    void remove(long id);
}
