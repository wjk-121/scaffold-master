package com.scaffold.system.controller;

import com.scaffold.common.domain.R;
import com.scaffold.system.service.NoticeService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import org.springframework.web.bind.annotation.*;

import java.util.List;

/** 面向所有登录账号，不要求具有参数管理权限。只返回已公开的公告和本人的阅读状态。 */
@RestController
@RequestMapping("/api/notices")
public class NoticeController {
    private final NoticeService notices;

    public NoticeController(NoticeService notices) {
        this.notices = notices;
    }

    @GetMapping
    public R<List<NoticeService.Notice>> list() {
        return R.success(notices.list());
    }

    public record Receipt(@NotBlank @Size(max = 36) String version) {}

    // 重复确认同一版本，结果保持不变。只记录版本，不上传公告正文。
    @PutMapping("/{id}/read")
    public R<Void> acknowledge(@PathVariable long id, @Valid @RequestBody Receipt receipt) {
        notices.acknowledge(id, receipt.version());
        return R.success(null);
    }
}
