package com.scaffold.admin;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.scaffold.common.exception.BusinessException;
import com.scaffold.system.domain.dto.*;
import com.scaffold.framework.security.CaptchaService;
import com.scaffold.system.domain.AuthUserRow;
import com.scaffold.system.mapper.AuthMapper;
import com.scaffold.system.mapper.BarkMapper;
import com.scaffold.system.mapper.InstallationMapper;
import com.scaffold.system.mapper.SystemManagementMapper;
import com.scaffold.system.service.*;
import org.junit.jupiter.api.Test;
import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.data.redis.core.ValueOperations;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.security.crypto.password.PasswordEncoder;

import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.*;
import static org.mockito.Mockito.*;

/** 纯内存规则测试，不启动 Spring 服务，不连接 MySQL、Redis 或推送网关。 */
class AccessRulesTest {
    private final InstallationMapper state = mock(InstallationMapper.class);
    private final SystemManagementMapper users = mock(SystemManagementMapper.class);
    private final AuthMapper auth = mock(AuthMapper.class);
    private final PasswordEncoder encoder = mock(PasswordEncoder.class);
    private final InstallationService app = new InstallationService(state, users, auth, encoder, "sample");

    private void validInstall() {
        when(state.verifiedDatabase(anyBoolean())).thenReturn("sample");
        when(state.owner()).thenReturn(null); // 新安装记录还没有绑定管理员
        when(state.menus()).thenReturn(1L);
        when(state.adminRole()).thenReturn(9L);
    }

    @Test
    void onlyLocalHostCanSetUp() {
        MockHttpServletRequest request = new MockHttpServletRequest();
        assertThat(HostAccess.local(request)).isTrue();
        request.addHeader("X-Scaffold-Remote", "1");
        assertThat(HostAccess.local(request)).isFalse();
        request.removeHeader("X-Scaffold-Remote");
        request.setRemoteAddr("192.0.2.10");
        request.addHeader("X-Forwarded-For", "127.0.0.1");
        assertThatThrownBy(() -> HostAccess.requireLocal(request)).isInstanceOf(BusinessException.class);
    }

    @Test
    void badDatabaseAndIncompleteHistoryNeverOfferInitialization() {
        assertThatThrownBy(app::ready).isInstanceOf(BusinessException.class);
        validInstall();
        when(state.userCount()).thenReturn(2L);
        assertThatThrownBy(app::ready).isInstanceOf(BusinessException.class);
        when(state.owner()).thenReturn(42L);
        when(state.active(42L)).thenReturn(1);
        assertThatThrownBy(app::ready).isInstanceOf(BusinessException.class);
        when(state.holders(9L)).thenReturn(List.of(42L, 43L));
        assertThatThrownBy(app::ready).isInstanceOf(BusinessException.class);
        verifyNoInteractions(users);
    }

    @Test
    void initializedOwnerBlocksSecondAttemptAndOnlyPhysicalRemovalReopensIt() {
        validInstall();
        assertThat(app.ready()).isFalse();
        when(encoder.encode(anyString())).thenReturn("encoded");
        when(state.assign(42L)).thenReturn(1);
        doAnswer(call -> {
            Map<String, Object> row = call.getArgument(0);
            assertThat(row).containsEntry("password", "encoded").containsEntry("username", "13800138000");
            row.put("id", 42L);
            return 1;
        }).when(users).insertUser(anyMap(), eq("setup"));
        app.initialize("示例", "138-0013-8000", "Sample!78", "Sample!78");
        verify(state).verifiedDatabase(true);
        verify(users).insertUserRole(42L, 9L);
        when(state.owner()).thenReturn(42L);
        when(state.holders(9L)).thenReturn(List.of(42L));
        when(state.active(42L)).thenReturn(1);
        assertThat(app.ready()).isTrue();
        assertThatThrownBy(() -> app.initialize("示例", "13800138000", "Sample!78", "Sample!78"))
                .isInstanceOf(BusinessException.class).hasMessageContaining("已创建");
        verify(users, times(1)).insertUser(anyMap(), anyString());
        when(state.active(42L)).thenReturn(0);
        assertThatThrownBy(app::ready).isInstanceOf(BusinessException.class);
        when(state.active(42L)).thenReturn(null);
        assertThat(app.ready()).isFalse();
    }

    @Test
    void passwordBoundsMatchFrontEnd() {
        for (String raw : List.of("", "1234567", "ab 12345", "a".repeat(17))) {
            assertThatThrownBy(() -> AccountRules.password(raw)).isInstanceOf(BusinessException.class);
        }
        assertThat(AccountRules.password("a".repeat(15) + "😊")).endsWith("😊");
        assertThat(AccountRules.account("a-b@example.com")).isEqualTo("a-b@example.com");
    }

    @Test
    void recreatedAccountCannotInheritPreviousSession() {
        AuthUserRow current = new AuthUserRow();
        current.setId(52L);
        current.setStatus(1);
        when(auth.selectUserByUsername("example")).thenReturn(current);
        SystemPermissionResolver accounts = new SystemPermissionResolver(auth);
        assertThat(accounts.isCurrentAccount("example", 41L)).isFalse();
        assertThat(accounts.isCurrentAccount("example", 52L)).isTrue();
    }

    @Test
    void ordinaryUserActionsCannotModifyOwner() {
        when(users.isOwner(42L)).thenReturn(1);
        SystemManagementService accounts = new SystemManagementService(users, encoder, mock(SystemPermissionResolver.class));
        assertThatThrownBy(() -> accounts.updateUser(42L, null)).isInstanceOf(BusinessException.class);
        assertThatThrownBy(() -> accounts.updateUserStatus(42L, null)).isInstanceOf(BusinessException.class);
        assertThatThrownBy(() -> accounts.deleteUser(42L)).isInstanceOf(BusinessException.class);
        assertThatThrownBy(() -> accounts.resetUserPassword(42L, null)).isInstanceOf(BusinessException.class);
    }

    @Test
    @SuppressWarnings("unchecked")
    void captchaIsAnImageAndIsConsumedOnce() {
        StringRedisTemplate redis = mock(StringRedisTemplate.class);
        ValueOperations<String, String> values = mock(ValueOperations.class);
        when(redis.opsForValue()).thenReturn(values);
        CaptchaService service = new CaptchaService(redis);
        var result = service.generate();
        assertThat(result).containsOnlyKeys("image", "uuid");
        assertThat(result.get("image")).startsWith("data:image/png;base64,iVBOR");
        when(values.getAndDelete("captcha:" + result.get("uuid"))).thenReturn("ABC2", (String) null);
        assertThat(service.verify(result.get("uuid"), "abc2")).isTrue();
        assertThat(service.verify(result.get("uuid"), "abc2")).isFalse();
    }

    @Test
    void barkAcceptsOfficialDeviceAddressButNeverSendsOnSave() {
        AuthService login = mock(AuthService.class);
        AuthUserRow person = new AuthUserRow();
        person.setId(41L);
        person.setUsername("example");
        when(login.verifyCurrent("test")).thenReturn(person);
        BarkMapper mapper = mock(BarkMapper.class);
        BarkGateway gateway = mock(BarkGateway.class);
        BarkService service = new BarkService(login, mapper, gateway, mock(StringRedisTemplate.class),
                mock(CaptchaService.class), "a".repeat(32), "sample");
        service.change("test", "save", "https://api.day.app/sampleKey1234");
        verify(mapper).save(eq(41L), argThat(value -> !value.contains("sampleKey")), eq("1234"), eq("example"));
        assertThatThrownBy(() -> service.change("test", "save", "https://example.com/sampleKey1234"))
                .isInstanceOf(BusinessException.class);
        verifyNoInteractions(gateway);
    }

    // 首次设置的姓名、联系方式和密码必须在建账号之前通过，避免留下半条数据。
    @Test
    void invalidOwnerFieldsAreRejectedBeforeWriting() {
        validInstall();
        for (String bad : List.of("张#明", "张\u200B明", "姓名1", "字".repeat(65))) {
            assertThatThrownBy(() -> app.initialize(bad, "13800138000", "Sample!78", "Sample!78"))
                    .isInstanceOf(BusinessException.class);
        }
        assertThatThrownBy(() -> app.initialize("示例", "138--0013-8000", "Sample!78", "Sample!78"))
                .isInstanceOf(BusinessException.class);
        verifyNoInteractions(users);
    }

    @Test
    void namesAndContactsKeepLegitimateSeparators() {
        assertThat(AccountRules.name("阿依·古丽", false)).isEqualTo("阿依·古丽");
        assertThat(AccountRules.name("客服_02", true)).isEqualTo("客服_02");
        assertThat(AccountRules.account("138 0013-8000")).isEqualTo("13800138000");
        assertThat(AccountRules.email("team.ops+1@test-mail.org")).endsWith("@test-mail.org");
        assertThat(AccountRules.contactPhone("010-12345678-101")).endsWith("-101");
        for (String invalid : List.of("name@bad-.org", "a@b..com", "a b", "用户#1", "___", "138--00138000", "a\u200Bb")) {
            assertThatThrownBy(() -> AccountRules.account(invalid)).isInstanceOf(BusinessException.class);
        }
        assertThatThrownBy(() -> AccountRules.password("abc\u200B12345")).isInstanceOf(BusinessException.class);
    }

    @Test
    void systemFieldsRejectInvalidEditsBeforeSaving() {
        SystemManagementService service = new SystemManagementService(users, encoder, mock(SystemPermissionResolver.class));
        MenuWriteRequest menu = new MenuWriteRequest();
        menu.setName("用户列表");
        menu.setPath("/system/user");
        menu.setComponent("../index");
        assertThatThrownBy(() -> service.createMenu(menu)).isInstanceOf(BusinessException.class).hasMessageContaining("组件");
        menu.setComponent("system/user/index");
        menu.setPermission("system::add");
        assertThatThrownBy(() -> service.updateMenu(10L, menu)).isInstanceOf(BusinessException.class).hasMessageContaining("权限");
        ConfigWriteRequest config = new ConfigWriteRequest();
        config.setKey("sys..bad");
        assertThatThrownBy(() -> service.updateConfig(3L, config)).isInstanceOf(BusinessException.class).hasMessageContaining("键名");
        config.setKey(null);
        config.setValue("x".repeat(501));
        assertThatThrownBy(() -> service.updateConfig(3L, config)).isInstanceOf(BusinessException.class).hasMessageContaining("500");
        PostWriteRequest post = new PostWriteRequest();
        post.setPostCode("QA#");
        assertThatThrownBy(() -> service.createPost(post)).isInstanceOf(BusinessException.class).hasMessageContaining("岗位编码");
        post.setPostCode("QA-1");
        post.setSort(-1);
        assertThatThrownBy(() -> service.updatePost(1L, post)).isInstanceOf(BusinessException.class).hasMessageContaining("排序");
        verifyNoInteractions(users);
    }

    @Test
    void sortNumbersNeverRoundOffSilently() throws Exception {
        ObjectMapper json = new ObjectMapper();
        assertThat(json.readValue("{\"sort\":12}", PostWriteRequest.class).getSort()).isEqualTo(12);
        for (String raw : List.of("1.5", "1e3", "\"12.3\"", "2147483648")) {
            assertThatThrownBy(() -> json.readValue("{\"sort\":" + raw + "}", PostWriteRequest.class))
                    .isInstanceOf(java.io.IOException.class);
        }
    }

    @Test
    void partialConfigUpdatesMayContainBusinessPunctuation() {
        SystemManagementService service = new SystemManagementService(users, encoder, mock(SystemPermissionResolver.class));
        ConfigWriteRequest config = new ConfigWriteRequest();
        config.setValue("{\"url\":\"https://example.com?a=1&b=2\"}");
        when(users.updateConfig(eq(8L), anyMap(), anyString())).thenReturn(1);
        service.updateConfig(8L, config);
        verify(users).updateConfig(eq(8L), argThat(row -> config.getValue().equals(row.get("value"))), anyString());
    }
}
