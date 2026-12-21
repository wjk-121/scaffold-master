package com.scaffold.system.service;

import com.scaffold.common.exception.BusinessException;
import com.scaffold.system.mapper.NoticeMapper;
import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.stereotype.Service;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.UUID;
import java.util.regex.Pattern;
import java.util.stream.IntStream;

@Service
public class NoticeService {
    // 数据库的比较可能忽略大小写。返回内容前再逐字核对公开键名，不能仅凭前缀放行。
    private static final Pattern PUBLIC_KEY = Pattern.compile("notice[.]public[.](static|scroll|popup)[.][0-9]{13}");
    private final AuthService auth;
    private final NoticeMapper mapper;
    private final StringRedisTemplate redis;

    public NoticeService(AuthService auth, NoticeMapper mapper, StringRedisTemplate redis) {
        this.auth = auth;
        this.mapper = mapper;
        this.redis = redis;
    }

    /** id 公告编号，version 内容版本，mode 展示方式，title 标题，body 正文，updated 更新时间，read 当前账号是否确认。 */
    public record Notice(String id, String version, String mode, String title, String body, String updated, boolean read) {}

    // 账号来自当前登录会话。接口不接收客户端指定的用户编号。
    private String accountKey() {
        return "scaffold:notice:read:" + auth.currentUserRow().getId();
    }

    private List<NoticeMapper.Row> published() {
        return mapper.published().stream()
                .filter(row -> PUBLIC_KEY.matcher(row.noticeKey()).matches())
                .toList();
    }

    // 同一秒内也可能修改两次。把标题和正文带入版本计算，避免把新内容当成已看过的旧公告。
    private String version(NoticeMapper.Row row) {
        String source = String.join("\n", row.noticeKey(), row.updated(), row.title(), row.body());
        return UUID.nameUUIDFromBytes(source.getBytes(StandardCharsets.UTF_8)).toString();
    }

    public List<Notice> list() {
        String key = accountKey();
        var rows = published();
        if (rows.isEmpty()) return List.of();
        // 只按在发公告的编号一次读取确认记录。Redis 按请求顺序返回，没读过的位置为空。
        var ids = rows.stream().map(row -> Long.toString(row.id())).toList();
        var receipts = redis.<String, String>opsForHash().multiGet(key, ids);
        return IntStream.range(0, rows.size()).mapToObj(index -> {
            var row = rows.get(index);
            String revision = version(row);
            return new Notice(ids.get(index), revision, row.noticeKey().split("[.]")[2], row.title(), row.body(),
                    row.updated(), revision.equals(receipts.get(index)));
        }).toList();
    }

    public void acknowledge(long id, String revision) {
        String key = accountKey();
        // 弹窗打开后管理员可能修改或撤回。只允许确认用户真正看到的那一版。
        var row = published().stream().filter(item -> item.id() == id).findFirst()
                .orElseThrow(() -> new BusinessException("公告已撤回，请刷新公告列表"));
        if (!version(row).equals(revision)) throw new BusinessException("公告已更新，请重新阅读后确认");
        redis.<String, String>opsForHash().put(key, Long.toString(id), revision);
    }
}
