package com.scaffold.system.service;

import com.scaffold.common.exception.BusinessException;
import com.scaffold.system.mapper.AuthMapper;
import com.scaffold.system.mapper.InstallationMapper;
import com.scaffold.system.mapper.SystemManagementMapper;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@Service
public class InstallationService {
    private final InstallationMapper install;
    private final SystemManagementMapper users;
    private final AuthMapper auth;
    private final PasswordEncoder encoder;
    private final String database;

    public InstallationService(InstallationMapper install, SystemManagementMapper users, AuthMapper auth,
                               PasswordEncoder encoder, @Value("${DB_NAME:scaffold_system}") String database) {
        this.install = install;
        this.users = users;
        this.auth = auth;
        this.encoder = encoder;
        this.database = database;
    }

    // 未完成安装、实例变更、角色失效或历史数据不一致时必须停下来，不能展示创建表单。
    private boolean inspect(boolean lock) {
        if (!database.equals(install.verifiedDatabase(lock)) || install.menus() == 0) throw inconsistent();
        Long role = install.adminRole();
        if (role == null) throw inconsistent();
        Long owner = install.owner();
        List<Long> holders = install.holders(role);
        if (owner == null) {
            if (!holders.isEmpty() || install.userCount() != 0) throw inconsistent();
            return false;
        }
        Integer active = install.active(owner);
        if (active == null && (holders.isEmpty() || holders.equals(List.of(owner)))) return false;
        if (!Integer.valueOf(1).equals(active) || !holders.equals(List.of(owner))) throw inconsistent();
        return true;
    }

    @Transactional(readOnly = true)
    public boolean ready() {
        return inspect(false);
    }

    public void requireReady() {
        if (!ready()) throw new BusinessException("请先在服务器本机创建超级管理员");
    }

    /** 在同一个事务中核验、建账号、分配角色并写回编号。任何一项失败都不留下半个账号。 */
    @Transactional
    public void initialize(String name, String mobile, String password, String confirmation) {
        if (inspect(true)) throw new BusinessException(409, "管理员已创建，请返回登录");
        // 与用户管理共用联系方式校验，首位管理员需要填写真实姓名。
        String phone = AccountRules.mobile(mobile);
        String nickname = AccountRules.name(name, false);
        if (!AccountRules.password(password).equals(confirmation)) throw new BusinessException("两次输入的密码不一致");
        if (!auth.findLogin(phone).isEmpty()) throw new BusinessException("手机号已被使用，请核实原账号");
        Long previous = install.owner();
        Long role = install.adminRole();
        if (previous != null) install.removeOrphan(previous, role);
        Map<String, Object> row = new LinkedHashMap<>();
        row.put("nickname", nickname);
        row.put("phone", phone);
        row.put("username", phone);
        row.put("password", encoder.encode(password));
        row.put("status", 1);
        users.insertUser(row, "setup");
        long id = ((Number) row.get("id")).longValue();
        // 旧版数据库重启后可能复用被删除的最大编号，遇到此情况停止并回滚，避免继承旧数据。
        if (previous != null && previous == id) throw new BusinessException("管理员编号被重复使用，请核查数据库自增序列");
        users.insertUserRole(id, role);
        if (install.assign(id) != 1) throw inconsistent();
    }

    private BusinessException inconsistent() {
        return new BusinessException(503, "无法核实数据库或管理员状态，请联系运维检查安装记录");
    }
}
