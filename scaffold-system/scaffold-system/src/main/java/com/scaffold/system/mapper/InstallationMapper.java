package com.scaffold.system.mapper;

import org.apache.ibatis.annotations.*;
import java.util.List;

@Mapper
public interface InstallationMapper {
    // 两个浏览器同时提交时，后到的必须等前一个事务提交后重新检查。
    @Select("""
            <script>
            SELECT db_name FROM sys_installation WHERE id=1 AND db_name=DATABASE() AND server_id=@@server_uuid
            <if test="lock">FOR UPDATE</if>
            </script>
            """)
    String verifiedDatabase(@Param("lock") boolean lock);

    @Select("SELECT owner_id FROM sys_installation WHERE id=1")
    Long owner();

    @Select("SELECT id FROM sys_role WHERE role_code='super_admin' AND builtin=1 AND status=1 AND deleted=0")
    Long adminRole();

    @Select("SELECT user_id FROM sys_user_role WHERE role_id=#{role}")
    List<Long> holders(long role);

    @Select("SELECT COUNT(*) FROM sys_user")
    long userCount();

    @Select("SELECT IF(deleted=0 AND status=1, 1, 0) FROM sys_user WHERE id=#{id}")
    Integer active(long id);

    @Select("SELECT COUNT(*) FROM sys_menu WHERE status=1 AND visible=1 AND menu_type='menu'")
    long menus();

    @Update("UPDATE sys_installation SET owner_id=#{owner}, update_by='setup' WHERE id=1")
    int assign(long owner);

    @Delete("DELETE FROM sys_user_role WHERE user_id=#{user} AND role_id=#{role}")
    void removeOrphan(@Param("user") long user, @Param("role") long role);
}
