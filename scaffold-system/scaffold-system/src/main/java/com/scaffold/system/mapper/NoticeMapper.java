package com.scaffold.system.mapper;

import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Select;

import java.util.List;

/** 只读公告。发布、编辑和撤回沿用参数管理已有的授权、校验和操作日志。 */
@Mapper
public interface NoticeMapper {
    // 只取专门发布的自定义参数。普通配置、内置值、备注和维护人都不能下发给普通登录用户。
    @Select("""
            SELECT id, config_key AS noticeKey, config_name AS title, config_value AS body,
                   DATE_FORMAT(update_time, '%Y-%m-%d %H:%i:%s') AS updated
            FROM sys_config
            WHERE builtin = 0 AND config_key LIKE 'notice.public.%'
              AND config_key REGEXP '^notice[.]public[.](static|scroll|popup)[.][0-9]{13}$'
            ORDER BY update_time DESC, id DESC
            """)
    List<Row> published();

    // 按上面的列顺序读取编号、公开键名、标题、正文和更新时间。
    record Row(long id, String noticeKey, String title, String body, String updated) {}
}
