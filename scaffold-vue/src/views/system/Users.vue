<script setup lang="ts">
import { vHint } from '@/directives/hint'
import { computed, onBeforeUnmount, onMounted, reactive, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { pathOf } from '@/composables/auth'
import { Avatar, Field, HoverCard, Segmented, Select, StatusTag, Switch, Tag, TextInput, type Column } from '@/components/ui'
import { DeptSelect, DeptTree, DictSelect, FormDialog, ListPage, PermissionButton } from '@/components/business'
import BoardView, { type BoardColumn } from '@/components/business/BoardView.vue'
import { systemApi, type UserRow } from '@/api'
import { useTask } from '@/composables/task'
import { useListPage } from '@/composables/list'
import { useViewMode } from '@/composables/view'
import { hasPermission } from '@/directives/permission'
import { confirm, confirmChanges } from '@/composables/confirm'
import { reviewSelection } from '@/utils/review'
import { pushToast, toastError } from '@/composables/toast'
import { flattenDepts } from '@/composables/dept'
import type { Dept } from '@/data'
import PasswordField from '@/components/ui/PasswordField.vue'
import { accountOf, nameError, passwordError, usernameError } from '@/utils/credentials'
import { useFormValidation } from '@/composables/formValidation'
import { email, phone, required } from '@/utils/validate'

const route = useRoute()
const router = useRouter()
/* 权限溯源：跳到角色页的溯源视图并聚焦该用户 */
const tracePath = computed(() => pathOf('system/role/index'))
function openTrace(row: UserRow) {
  if (tracePath.value) router.push({ path: tracePath.value, query: { trace: `user:${row.id}` } })
}
const list = useListPage<UserRow, { keyword: string; status: string; deptId: number | null }>({
  // 从命令面板选中用户时带入账号关键词
  query: { keyword: typeof route.query.keyword === 'string' ? route.query.keyword : '', status: '', deptId: null },
  fetch: (params, signal) => systemApi.users.list(params, signal),
  exporter: systemApi.users.export,
  exportName: '用户列表.csv',
})

const columns: Column[] = [
  { key: 'nickname', title: '用户', minWidth: 200 },
  { key: 'deptName', title: '部门' },
  { key: 'postName', title: '岗位' },
  { key: 'roleName', title: '角色' },
  { key: 'phone', title: '手机号' },
  { key: 'status', title: '状态', width: 96 },
  { key: 'createTime', title: '创建时间', width: 150 },
  { key: 'actions', title: '操作', width: 150, className: 'col-actions' },
]

/* ── 看板视图：按部门 / 角色 / 状态分列；只有「按状态」允许拖动（改状态是单字段接口） ── */
const view = useViewMode('users', 'table', ['table', 'board'] as const, 'table')
const VIEWS = [{ label: '列表', value: 'table' as const }, { label: '看板', value: 'board' as const }]
type GroupBy = 'dept' | 'role' | 'status'
const groupBy = useViewMode<GroupBy>('users.group', 'dept', ['dept', 'role', 'status'] as const)
const GROUPS = [{ label: '按部门', value: 'dept' as GroupBy }, { label: '按角色', value: 'role' as GroupBy }, { label: '按状态', value: 'status' as GroupBy }]
const BOARD_LIMIT = 100 // 与后端分页上限一致
const boardRows = ref<UserRow[]>([])
const boardTotal = ref(0)
const boardKeyword = ref(list.query.keyword)
// 扩展视图独立取数，重试时无需刷新整页，也不影响表格的筛选和分页。
const boardTask = useTask(error => toastError(error, '看板数据加载失败'))
const canEditStatus = hasPermission('system:user:edit')

async function loadBoard() {
  const keyword = boardKeyword.value || undefined
  await boardTask.run(({ signal }) => systemApi.users.list({ keyword, pageNum: 1, pageSize: BOARD_LIMIT }, signal), page => {
    boardRows.value = page.rows
    boardTotal.value = page.total
  }, () => { boardRows.value = []; boardTotal.value = 0 })
}
watch(view, (v) => { if (v === 'board') loadBoard() }, { immediate: true })
let keywordTimer = 0
onBeforeUnmount(() => window.clearTimeout(keywordTimer))
watch(boardKeyword, () => {
  window.clearTimeout(keywordTimer)
  keywordTimer = window.setTimeout(loadBoard, 320)
})

const boardColumns = computed<BoardColumn<UserRow>[]>(() => {
  const rows = boardRows.value
  if (groupBy.value === 'status') {
    return [
      { key: 1, title: '正常', items: rows.filter(r => r.status === 1) },
      { key: 0, title: '停用', items: rows.filter(r => r.status !== 1) },
    ]
  }
  const field = groupBy.value === 'dept' ? 'deptName' : 'roleName'
  const groups = new Map<string, UserRow[]>()
  rows.forEach((row) => {
    const name = row[field] || (groupBy.value === 'dept' ? '未分配部门' : '未分配角色')
    groups.set(name, [...(groups.get(name) ?? []), row])
  })
  return [...groups.entries()]
    .sort((a, b) => b[1].length - a[1].length)
    .map(([title, items]) => ({ key: title, title, items, accepts: false }))
})

async function moveStatus({ item, to }: { item: UserRow; to: BoardColumn<UserRow> }) {
  if (item.protectedAccount) { pushToast('超级管理员受保护，不能变更状态', 'warning'); return false }
  const status = Number(to.key)
  if (status === 0) {
    const ok = await confirm({ title: '停用账号', message: `确认停用「${item.nickname}」吗？停用后该账号将无法登录。`, confirmText: '停用', danger: true })
    if (!ok) return false
  }
  try {
    await systemApi.users.updateStatus(item.id, status)
    pushToast(`已${status ? '启用' : '停用'}「${item.nickname}」`)
    await Promise.all([loadBoard(), list.load()])
    return true
  } catch (error) {
    toastError(error, '状态更新失败')
    return false
  }
}

/* ── 选项 ── */
const roles = ref<Array<{ id: number; name: string }>>([])
const posts = ref<Array<{ id: number; name: string }>>([])
const departments = ref<Dept[]>([])
const roleOptions = computed(() => roles.value.map(r => ({ label: r.name, value: r.id })))
const postOptions = computed(() => posts.value.map(p => ({ label: p.name, value: p.id })))

onMounted(async () => {
  try {
    const options = await systemApi.users.options()
    roles.value = options.roles
    posts.value = options.posts
    departments.value = options.depts as unknown as Dept[]
  } catch (error) {
    toastError(error, '角色与岗位选项加载失败')
  }
})

// 左侧部门树筛选
watch(() => list.query.deptId, () => list.search())

/* ── 新增 / 编辑 ── */
interface UserForm {
  id?: number
  username: string
  nickname: string
  password: string
  phone: string
  email: string
  deptId: number | null
  roleId: number | null
  postId: number | null
  status: number
}
const emptyForm = (): UserForm => ({
  username: '', nickname: '', password: '', phone: '', email: '',
  deptId: list.query.deptId, roleId: null, postId: null, status: 1,
})
const dialog = ref(false)
const saving = ref(false)
const form = reactive<UserForm>(emptyForm())
const isEdit = computed(() => Boolean(form.id))
// 输入时按字段提示，保存时再完整检查。新建、编辑和重新打开共用同一套规则。
const { errors, reset: resetErrors, check: checkForm } = useFormValidation(form, () => ({
  username: isEdit.value ? [] : [required('请输入登录账号'), v => usernameError(String(v)) || undefined],
  nickname: [required('请输入用户姓名'), v => nameError(String(v), true) || undefined],
  password: isEdit.value ? [] : [required('请输入初始密码'), v => passwordError(String(v)) || undefined],
  phone: [phone],
  email: [email],
  deptId: [required('请选择所属部门')],
  roleId: [required('请选择角色')],
}))

// 关闭弹窗时清空密码，避免下次打开仍然保留。
watch(dialog, open => { if (!open) form.password = '' })

function openCreate() {
  Object.assign(form, emptyForm(), { id: undefined })
  resetErrors()
  dialog.value = true
}

// 只记录权限相关的原值及显示名称，密码和联系方式不进入确认框。
let originalAccess: Pick<UserRow, 'deptName' | 'roleName' | 'postName' | 'status'> | undefined
function openEdit(row: UserRow) {
  originalAccess = { deptName: row.deptName, roleName: row.roleName, postName: row.postName, status: row.status }
  const dept = flattenDepts(departments.value).find(d => d.dept.name === row.deptName)
  Object.assign(form, {
    id: row.id,
    username: row.username,
    nickname: row.nickname,
    password: '',
    phone: row.phone ?? '',
    email: row.email ?? '',
    deptId: dept?.dept.id ?? null,
    roleId: roles.value.find(r => r.name === row.roleName)?.id ?? null,
    postId: posts.value.find(p => p.name === row.postName)?.id ?? null,
    status: row.status,
  })
  resetErrors()
  dialog.value = true
}

async function submit() {
  if (!checkForm()) return
  saving.value = true
  const payload = {
    username: form.username.trim(),
    nickname: form.nickname.trim(),
    phone: accountOf(form.phone) || undefined,
    email: form.email.trim() || undefined,
    deptId: form.deptId ?? undefined,
    status: form.status,
    roleIds: form.roleId ? [form.roleId] : [],
    postIds: form.postId ? [form.postId] : [],
  }
  try {
    if (form.id) {
      const id = form.id
      const before = originalAccess
      if (before && !await confirmChanges(form.username, [
        ['部门', before.deptName, flattenDepts(departments.value).find(d => d.dept.id === payload.deptId)?.dept.name],
        ['角色', before.roleName, roles.value.find(r => r.id === payload.roleIds[0])?.name],
        ['岗位', before.postName, posts.value.find(p => p.id === payload.postIds[0])?.name],
        ['登录状态', before.status ? '允许登录' : '停用', payload.status ? '允许登录' : '停用'],
      ])) return
      if (!dialog.value || form.id !== id) return
      await systemApi.users.update(id, payload)
      pushToast('用户信息已更新')
    } else {
      await systemApi.users.create({ ...payload, password: form.password })
      pushToast('用户已新增')
    }
    dialog.value = false
    await list.load()
  } catch (error) {
    toastError(error, '用户保存失败')
  } finally {
    saving.value = false
  }
}

/* ── 重置密码 ── */
const resetTarget = ref<UserRow | null>(null)
const resetPassword = ref('')
const resetError = ref('')
const resetting = ref(false)

watch(resetTarget, row => { if (!row) resetPassword.value = '' })
watch(resetPassword, () => { resetError.value = '' })

function openReset(row: UserRow) {
  resetTarget.value = row
  resetPassword.value = ''
  resetError.value = ''
}

async function submitReset() {
  if (!resetTarget.value) return
  if (resetting.value) return
  resetError.value = passwordError(resetPassword.value)
  if (resetError.value) return
  resetting.value = true
  try {
    // 二次确认只核对账号，密码原文不进入对比、提示或通知。
    const target = resetTarget.value
    if (!await confirm({ title: '重置密码', message: '重置后原密码立即失效，请核对账号。', danger: true,
      targets: [`${target.nickname}（@${target.username}）`], confirmText: '确认重置' })) return
    if (resetTarget.value !== target) return
    await systemApi.users.resetPassword(target.id, resetPassword.value)
    pushToast(`已重置「${resetTarget.value.nickname}」的密码`)
    resetTarget.value = null
  } catch (error) {
    toastError(error, '密码重置失败')
  } finally {
    resetting.value = false
  }
}

/* ── 删除 / 批量 ── */
async function remove(row: UserRow) {
  const ok = await confirm({ title: '删除用户', message: `确认删除用户「${row.nickname}」吗？删除后该账号将无法登录。`, confirmText: '删除', danger: true })
  if (!ok) return
  try {
    await systemApi.users.remove(row.id)
    pushToast('用户已删除')
    await list.load()
  } catch (error) {
    toastError(error, '用户删除失败')
  }
}

// 全选里若包含超管，先排除保护账号，再逐项汇总，避免一次失败掩盖其他结果。
async function batchUsers(ids: (string | number)[], verb: string, run: (id: number) => Promise<unknown>) {
  const { targets, skipped } = reviewSelection(ids, list.rows.value)
  const selected = targets.map(row => row.id)
  if (!selected.length) return pushToast('所选账号受保护或已不在当前列表，未执行操作', 'warning')
  const deleting = verb === '删除'
  const effect = deleting ? '删除后无法恢复。' : verb === '停用' ? '停用后这些账号无法登录。' : '启用后这些账号可以登录。'
  if (!await confirm({
    level: deleting ? 'critical' : verb === '停用' ? 'danger' : 'normal',
    title: '批量' + verb, confirmText: '确认' + verb,
    message: `将${verb} ${selected.length} 个账号。${effect}` + (skipped ? `已跳过 ${skipped} 个受保护或失效的账号。` : ''),
    targets: targets.map(row => `${row.nickname}（@${row.username}）`),
  })) return
  const results = await Promise.allSettled(selected.map(run))
  const done = results.filter(item => item.status === 'fulfilled').length
  const failed = selected.length - done
  const detail = [skipped && '跳过 ' + skipped + ' 个受保护或失效的账号', failed && '失败 ' + failed + ' 个'].filter(Boolean).join('，')
  pushToast('已' + verb + ' ' + done + ' 个用户' + (detail ? '，' + detail : ''), detail ? 'partial' : 'ok')
  await list.load()
}

async function batchStatus(ids: (string | number)[], status: 0 | 1) {
  await batchUsers(ids, status ? '启用' : '停用', id => systemApi.users.updateStatus(id, status))
}

async function batchRemove(ids: (string | number)[]) {
  await batchUsers(ids, '删除', id => systemApi.users.remove(id))
}
</script>

<template>
  <ListPage
    title="用户管理"
    desc="维护后台账号、所属部门、岗位与角色；停用的账号无法登录。"
    table-title="用户列表"
    :list="list"
    :columns="columns"
    selectable
    :min-width="1040"
    :alt-view="view === 'board'" :alt-task="boardTask"
  >
    <template #actions>
      <Segmented v-model="view" label="视图" :options="VIEWS" />
      <PermissionButton perm="system:user:add" variant="primary" icon="plus" @click="openCreate">新增用户</PermissionButton>
    </template>

    <template #alt>
      <div class="board-toolbar">
        <Segmented v-model="groupBy" label="分列方式" :options="GROUPS" />
        <TextInput v-model="boardKeyword" icon="search" placeholder="账号 / 姓名 / 手机号" clearable @enter="loadBoard" />
        <span class="spacer" />
        <span class="eyebrow">{{ boardTotal > BOARD_LIMIT ? `前 ${BOARD_LIMIT} / ${boardTotal}` : `共 ${boardTotal} 个账号` }}</span>
        <span v-if="groupBy === 'status' && canEditStatus" class="faint" style="font-size: 12px">拖动卡片切换启用 / 停用</span>
      </div>
      <BoardView
        :columns="boardColumns"
        item-key="id"
        :draggable="groupBy === 'status' && canEditStatus"
        :on-move="groupBy === 'status' && canEditStatus ? moveStatus : undefined"
        :empty-text="boardTask.loading ? '加载中…' : '暂无账号'"
      >
        <template #card="{ item }">
          <div class="ucard-head">
            <HoverCard :label="`查看${item.nickname}的名片`">
              <Avatar :name="item.nickname" :size="32" />
              <template #card>
                <div class="hc-head">
                  <Avatar :name="item.nickname" :size="40" />
                  <div>
                    <div class="hc-name">{{ item.nickname }}</div>
                    <div class="hc-sub">@{{ item.username }}</div>
                  </div>
                </div>
                <dl class="hc-rows">
                  <dt>部门</dt><dd>{{ item.deptName || '—' }}</dd>
                  <dt>岗位</dt><dd>{{ item.postName || '—' }}</dd>
                  <dt>手机</dt><dd class="tnum">{{ item.phone || '—' }}</dd>
                  <dt>邮箱</dt><dd>{{ item.email || '—' }}</dd>
                </dl>
              </template>
            </HoverCard>
            <div style="min-width: 0">
              <div v-hint.overflow class="ucard-name ellipsis">{{ item.nickname }}</div>
              <div v-hint.overflow class="ucard-sub ellipsis">@{{ item.username }} · {{ groupBy === 'dept' ? (item.postName || '未设岗位') : (item.deptName || '未分配部门') }}</div>
            </div>
          </div>
          <div class="ucard-tags">
            <Tag v-if="item.roleName && groupBy !== 'role'" tone="info">{{ item.roleName }}</Tag>
            <Tag v-if="item.postName && groupBy !== 'dept'">{{ item.postName }}</Tag>
          </div>
          <div class="ucard-foot">
            <span class="ucard-time">{{ item.lastLogin ? `最近登录 ${item.lastLogin}` : '从未登录' }}</span>
            <span :class="['ucard-state', { 'is-off': item.status !== 1 }]">{{ item.status === 1 ? '正常' : '停用' }}</span>
          </div>
        </template>
      </BoardView>
    </template>

    <template #side>
      <DeptTree v-model="list.query.deptId" :data="departments" />
    </template>

    <template #search>
      <Field label="关键词" wide>
        <TextInput v-model="list.query.keyword" icon="search" placeholder="账号 / 姓名 / 手机号" clearable @enter="list.search()" />
      </Field>
      <Field label="状态">
        <DictSelect v-model="list.query.status" type="sys_normal_disable" all-label="全部状态" />
      </Field>
    </template>

    <template #batch="{ ids }">
      <PermissionButton perm="system:user:edit" variant="text" size="sm" @click="batchStatus(ids, 1)">启用</PermissionButton>
      <PermissionButton perm="system:user:edit" variant="text" size="sm" @click="batchStatus(ids, 0)">停用</PermissionButton>
      <PermissionButton perm="system:user:remove" variant="text" size="sm" danger @click="batchRemove(ids)">删除</PermissionButton>
    </template>

    <template #cell-nickname="{ row }">
      <div class="cell-main">
        <HoverCard :label="`查看${row.nickname}的名片`">
          <Avatar :name="row.nickname" :size="32" />
          <template #card>
            <div class="hc-head">
              <Avatar :name="row.nickname" :size="40" />
              <div>
                <div class="hc-name">{{ row.nickname }}</div>
                <div class="hc-sub">@{{ row.username }}</div>
              </div>
            </div>
            <dl class="hc-rows">
              <dt>部门</dt><dd>{{ row.deptName || '—' }}</dd>
              <dt>角色</dt><dd>{{ row.roleName || '—' }}</dd>
              <dt>邮箱</dt><dd>{{ row.email || '—' }}</dd>
              <dt>最近登录</dt><dd class="tnum">{{ row.lastLogin || '从未登录' }}</dd>
            </dl>
          </template>
        </HoverCard>
        <div style="min-width: 0">
          <div v-hint.overflow class="cell-title ellipsis">{{ row.nickname }}</div>
          <div class="cell-sub">@{{ row.username }}</div>
        </div>
      </div>
    </template>
    <template #cell-postName="{ row }"><span class="muted">{{ row.postName || '—' }}</span></template>
    <template #cell-roleName="{ row }"><Tag v-if="row.roleName" tone="info">{{ row.roleName }}</Tag><span v-else class="faint">未分配</span></template>
    <template #cell-phone="{ row }"><span class="tnum muted">{{ row.phone || '—' }}</span></template>
    <template #cell-status="{ row }"><StatusTag :status="row.status" /></template>
    <template #cell-createTime="{ row }"><span class="tnum soft">{{ row.createTime }}</span></template>
    <template #cell-actions="{ row }">
      <span v-if="row.protectedAccount" class="muted">超级管理员受保护</span>
      <div v-else class="row-actions">
        <PermissionButton perm="system:user:edit" icon-only icon="edit" label="编辑" @click="openEdit(row)" />
        <PermissionButton v-if="tracePath" perm="system:role:list" icon-only icon="shield" label="权限溯源" @click="openTrace(row)" />
        <PermissionButton perm="system:user:resetPwd" icon-only icon="key" label="重置密码" @click="openReset(row)" />
        <PermissionButton perm="system:user:remove" icon-only icon="trash" label="删除" danger @click="remove(row)" />
      </div>
    </template>

    <FormDialog :open="dialog" :title="isEdit ? '编辑用户' : '新增用户'" :saving="saving" @close="dialog = false" @submit="submit">
      <Field label="登录账号" required hint="1–64 位文字、数字、点、下划线或短横线" :error="errors.username">
        <TextInput v-model="form.username" placeholder="字母、数字组合" :disabled="isEdit" :invalid="!!errors.username" autocomplete="off" />
      </Field>
      <Field label="用户姓名" required hint="最多 64 个字符，支持中外文姓名和数字" :error="errors.nickname">
        <TextInput v-model="form.nickname" placeholder="真实姓名" :invalid="!!errors.nickname" />
      </Field>
      <!-- 创建账号密码开始，不再预填统一密码 -->
      <PasswordField v-if="!isEdit" v-model="form.password" label="初始密码" :error="errors.password" />
      <!-- 创建账号密码结束 -->
      <Field label="手机号码" :error="errors.phone">
        <TextInput v-model="form.phone" type="tel" placeholder="11 位手机号，选填" :invalid="!!errors.phone" />
      </Field>
      <Field label="电子邮箱" :error="errors.email">
        <TextInput v-model="form.email" inputmode="email" placeholder="name@example.com，选填" :invalid="!!errors.email" />
      </Field>
      <Field label="所属部门" required :error="errors.deptId">
        <DeptSelect v-model="form.deptId" :data="departments" :invalid="!!errors.deptId" />
      </Field>
      <Field label="岗位">
        <Select v-model="form.postId" :options="postOptions" placeholder="选填" clearable />
      </Field>
      <Field label="角色" required :error="errors.roleId">
        <Select v-model="form.roleId" :options="roleOptions" :invalid="!!errors.roleId" />
      </Field>
      <Field label="账号状态" group>
        <Switch :model-value="form.status === 1" :label="form.status === 1 ? '正常，允许登录' : '停用，禁止登录'" @update:model-value="form.status = $event ? 1 : 0" />
      </Field>
    </FormDialog>

    <FormDialog
      :open="Boolean(resetTarget)"
      title="重置密码"
      :sub="resetTarget ? `${resetTarget.nickname}（@${resetTarget.username}）` : ''"
      :width="440"
      :saving="resetting"
      submit-text="确认重置"
      @close="resetTarget = null"
      @submit="submitReset"
    >
      <!-- 重置密码开始 -->
      <PasswordField v-model="resetPassword" label="新密码" :error="resetError" />
      <!-- 重置密码结束 -->
    </FormDialog>
  </ListPage>
</template>
