package com.scaffold.system.service;

import com.scaffold.common.exception.BusinessException;
import com.scaffold.framework.security.JwtService;
import com.scaffold.framework.security.TokenStore;
import com.scaffold.system.domain.AuthUserRow;
import com.scaffold.system.domain.MenuRow;
import com.scaffold.system.domain.dto.ChangePasswordRequest;
import com.scaffold.system.domain.dto.LoginRequest;
import com.scaffold.system.domain.vo.CurrentUserResponse;
import com.scaffold.system.domain.vo.LoginResponse;
import com.scaffold.system.domain.vo.RouteVO;
import com.scaffold.system.mapper.AuthMapper;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

@Service
public class AuthService {

    private static final String SUPER_ADMIN = "super_admin";

    private final AuthMapper authMapper;
    private final InstallationService installation;
    private final PasswordEncoder passwordEncoder;
    private final JwtService jwtService;
    private final TokenStore tokenStore;
    private final FactorService factors;

    public AuthService(AuthMapper authMapper, PasswordEncoder passwordEncoder, JwtService jwtService, TokenStore tokenStore, InstallationService installation, FactorService factors) {
        this.factors = factors;
        this.installation = installation;
        this.authMapper = authMapper;
        this.passwordEncoder = passwordEncoder;
        this.jwtService = jwtService;
        this.tokenStore = tokenStore;
    }

    public AuthUserRow findLogin(String input) {
        installation.requireReady();
        List<AuthUserRow> matches = authMapper.findLogin(AccountRules.account(input));
        return matches.size() == 1 ? matches.get(0) : null;
    }

    List<String> currentRoles(AuthUserRow user) {
        return authMapper.selectRoleCodes(user.getId());
    }

    public LoginResponse login(LoginRequest request) {
        AccountRules.password(request.getPassword());
        AuthUserRow user = findLogin(request.getUsername());
        if (user == null || !passwordEncoder.matches(request.getPassword(), user.getPassword())) {
            authMapper.insertLoginLog(user == null ? "unknown" : user.getUsername(), 0, "账号或密码错误");
            throw new BusinessException("账号或密码错误");
        }
        return signIn(user);
    }

    // 两种登录方式在这里会合，统一检查停用状态、签发登录凭证并记日志。
    LoginResponse signIn(AuthUserRow user) {
        if (user.getStatus() == null || user.getStatus() != 1) {
            authMapper.insertLoginLog(user.getUsername(), 0, "账号已停用");
            throw new BusinessException("账号已停用");
        }
        // 密码和 Bark 经过同一道检查。已绑定账号先返回短期核验编号，核对完成前不登记登录。
        String ticket = factors.challenge(user);
        if (ticket != null) return new LoginResponse(null, 0, ticket);
        return finishLogin(user);
    }

    public LoginResponse verifyFactor(String ticket, String code) {
        installation.requireReady();
        return finishLogin(factors.complete(ticket, code));
    }

    private LoginResponse finishLogin(AuthUserRow user) {
        var issued = jwtService.issue(user.getId(), user.getUsername());
        tokenStore.register(issued.identity(), jwtService.expiresSeconds());
        authMapper.insertLoginLog(user.getUsername(), 1, "登录成功");
        authMapper.updateLastLoginTime(user.getId());
        return new LoginResponse(issued.token(), jwtService.expiresSeconds());
    }

    public void logout() {
        Authentication authentication = SecurityContextHolder.getContext().getAuthentication();
        if (authentication != null && authentication.getCredentials() instanceof String token) {
            var identity = currentLogin();
            if (identity != null && identity.loginId() != null) {
                tokenStore.endLogin(identity.userId(), UUID.fromString(identity.loginId()));
            }
            tokenStore.revoke(token);
            authMapper.insertLoginLog(String.valueOf(authentication.getPrincipal()), 1, "退出登录");
        }
        SecurityContextHolder.clearContext();
    }

    // 目标账号始终取当前会话，不能由前端指定。当前窗口继续走原来的退出登录流程。
    public JwtService.Identity currentLogin() {
        var login = SecurityContextHolder.getContext().getAuthentication();
        if (login != null && login.getDetails() instanceof JwtService.Identity verified) return verified;
        var identity = login != null && login.getCredentials() instanceof String token ? jwtService.parseIdentity(token) : null;
        if (identity == null || identity.userId() == null) throw new BusinessException(401, "请重新登录");
        return identity;
    }

    public List<TokenStore.Device> devices() {
        var identity = currentLogin();
        return tokenStore.devices(identity.userId(), identity.loginId());
    }

    public void signOutDevice(UUID id) {
        var identity = currentLogin();
        if (id.toString().equals(identity.loginId())) throw new BusinessException("请使用头像菜单退出当前登录");
        tokenStore.endLogin(identity.userId(), id);
    }

    public CurrentUserResponse currentUser() {
        AuthUserRow user = currentUserRow();
        List<String> roleCodes = authMapper.selectRoleCodes(user.getId());
        return new CurrentUserResponse(
                user.getId(),
                user.getUsername(),
                user.getNickname(),
                user.getDeptId(),
                user.getDeptName(),
                roleCodes,
                roleCodes.contains(SUPER_ADMIN) ? authMapper.selectAllPermissions() : authMapper.selectPermissions(user.getId())
        );
    }

    public Map<String, Object> routes() {
        AuthUserRow user = currentUserRow();
        // 超级管理员不受角色菜单分配限制，新增菜单无需再授权即可见
        List<MenuRow> menus = authMapper.selectRoleCodes(user.getId()).contains(SUPER_ADMIN)
                ? authMapper.selectAllRouteMenus()
                : authMapper.selectRouteMenus(user.getId());
        return Map.of("routes", buildRoutes(menus));
    }

    public void changePassword(ChangePasswordRequest request) {
        AuthUserRow user = currentUserRow();
        if (!passwordEncoder.matches(AccountRules.currentPassword(request.getOldPassword()), user.getPassword())) {
            throw new BusinessException("旧密码不正确");
        }
        AccountRules.password(request.getNewPassword());
        if (passwordEncoder.matches(request.getNewPassword(), user.getPassword())) {
            throw new BusinessException("新密码不能与旧密码一致");
        }
        int updated = authMapper.updatePassword(user.getId(), user.getUsername(), passwordEncoder.encode(request.getNewPassword()));
        if (updated == 0) {
            throw new BusinessException("密码修改失败");
        }
    }

    /** 改绑推送通道时先让本人确认当前密码。 */
    public AuthUserRow verifyCurrent(String password) {
        AuthUserRow user = currentUserRow();
        if (!passwordEncoder.matches(AccountRules.currentPassword(password), user.getPassword())) throw new BusinessException("当前密码不正确");
        return user;
    }

    AuthUserRow currentUserRow() {
        String username = String.valueOf(SecurityContextHolder.getContext().getAuthentication().getPrincipal());
        AuthUserRow user = authMapper.selectUserByUsername(username);
        if (user == null || user.getStatus() == null || user.getStatus() != 1) {
            throw new BusinessException(401, "未认证或登录已过期");
        }
        return user;
    }

    private List<RouteVO> buildRoutes(List<MenuRow> menus) {
        Map<Long, RouteVO> byId = new LinkedHashMap<>();
        menus.stream()
                .sorted(Comparator.comparing(MenuRow::getParentId).thenComparing(MenuRow::getSort).thenComparing(MenuRow::getId))
                .forEach(menu -> byId.put(menu.getId(), toRoute(menu)));
        List<RouteVO> roots = new ArrayList<>();
        for (RouteVO route : byId.values()) {
            RouteVO parent = byId.get(route.getParentId());
            if (parent == null) {
                roots.add(route);
            } else {
                parent.getChildren().add(route);
            }
        }
        return roots;
    }

    private RouteVO toRoute(MenuRow menu) {
        RouteVO route = new RouteVO();
        route.setId(menu.getId());
        route.setParentId(menu.getParentId());
        route.setName(menu.getMenuName());
        route.setPath(menu.getPath());
        route.setComponent(menu.getComponent());
        route.setIcon(menu.getIcon());
        route.setPermission(menu.getPermission());
        return route;
    }
}
