<script setup lang="ts">
import { computed, onBeforeUnmount, ref, watch } from 'vue'
import { ApiError, type authApi, type FactorSetup, type FactorState } from '@/api'
import { Button, Checkbox, Field, Modal, TaskStatus, TextInput } from '@/components/ui'
import { useResource } from '@/composables/task'
import { confirm } from '@/composables/confirm'
import { pushToast } from '@/composables/toast'

const props = defineProps<{ open: boolean; source: Omit<typeof authApi.factor, 'login'> }>()
const emit = defineEmits<{ (e: 'close'): void }>()
const { task, data: state, load } = useResource<FactorState>()
const password = ref('')
const code = ref('')
const setup = ref<FactorSetup>()
const recovery = ref<string[]>([])
const saved = ref(false)
const busy = ref(false)
const error = ref('')
let active = true
let round = 0
const label = computed(() => state.value?.bound ? '关闭二次验证' : recovery.value.length ? '完成绑定' : setup.value ? '核对动态码' : '开始绑定')
const ready = computed(() => {
  if (!state.value?.installed || !state.value.configured) return false
  if (state.value.bound) return !!password.value && !!code.value.trim()
  if (recovery.value.length) return saved.value
  return setup.value ? /^\d{6}$/.test(code.value.trim()) : !!password.value
})

// 退出时清空所有敏感输入并撤销未完成的设置。网络中断时服务端草稿也会到期。
function reset() {
  if (setup.value) void props.source.cancel(setup.value.id).catch(() => {})
  setup.value = undefined
  password.value = code.value = error.value = ''
  recovery.value = []
  saved.value = false
}
watch(() => props.open, open => {
  reset()
  if (open) load(props.source.state, ++round)
  else task.reset()
}, { immediate: true })
onBeforeUnmount(() => { active = false; reset() })

async function close() {
  if (busy.value) return
  if (setup.value && !await confirm({
    title: '取消本次绑定', message: '本次二维码和恢复码将作废。以后可以重新开始。', confirmText: '取消绑定', danger: true,
  })) return
  emit('close')
}

// 同一窗口依次完成密码、动态码、保存恢复码三步。在最后一步成功前，原来的登录方式仍有效。
async function submit() {
  if (!ready.value || busy.value) return
  if (state.value?.bound && !await confirm({
    title: '关闭账号二次验证', message: '以后登录将不再核验动态码，原有恢复码同时作废。', confirmText: '确认关闭', danger: true,
  })) return
  if (!active) return
  busy.value = true
  error.value = ''
  try {
    if (state.value?.bound) {
      await props.source.remove(password.value, code.value.trim())
    } else if (!setup.value) {
      const result = await props.source.start(password.value)
      if (active) setup.value = result
      else void props.source.cancel(result.id).catch(() => {})
      password.value = ''
      return
    } else if (!recovery.value.length) {
      recovery.value = await props.source.check(setup.value.id, code.value.trim())
      setup.value = { id: setup.value.id, secret: '', qr: '' }
      code.value = ''
      return
    } else {
      await props.source.enable(setup.value.id, saved.value)
      setup.value = undefined
    }
    if (active) {
      pushToast(state.value?.bound ? '已关闭二次验证' : '已启用二次验证，下次登录时生效')
      emit('close')
    }
  } catch (reason) {
    error.value = reason instanceof ApiError ? reason.message : '操作未完成，请重新打开查看绑定状态'
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <!-- 验证器设置开始。未配置时仍可查看状态，不在浏览器内生成正式绑定资料。 -->
  <Modal :open="open" title="验证器与恢复码" :width="490" @close="close">
    <TaskStatus :task="task" label="验证器设置" />
    <div v-if="state" class="factor-settings">
      <p v-if="!state.installed">服务端尚未完成验证器数据表升级。</p>
      <p v-else-if="!state.configured">服务器尚未配置验证器密钥，请联系管理员。</p>
      <template v-else-if="recovery.length">
        <strong>请离线保存以下 {{ recovery.length }} 枚一次性恢复码</strong>
        <p>仅在本次显示。丢失验证器时可在登录第二步使用。请在 5 分钟内完成确认。</p>
        <code v-for="value in recovery" :key="value">{{ value }}</code>
        <Checkbox v-model="saved" :disabled="busy" label="我已妥善保存恢复码" />
      </template>
      <template v-else-if="setup">
        <p>用验证器应用扫描二维码，或手动填写下方密钥。请在 5 分钟内核对，不要把二维码和密钥发给他人。</p>
        <img v-if="setup.qr" :src="setup.qr" alt="验证器绑定二维码" />
        <code>{{ setup.secret }}</code>
        <Field label="验证器中的 6 位动态码">
          <TextInput v-model="code" inputmode="numeric" autocomplete="one-time-code" :disabled="busy" @enter="submit" />
        </Field>
      </template>
      <template v-else>
        <p v-if="state.bound">已启用二次验证，还剩 {{ state.remaining }} 枚恢复码。更换验证器前请先核对身份关闭旧绑定。</p>
        <p v-else>启用后，密码或 Bark 登录验证完成后还需核对验证器动态码或恢复码。请先准备好验证器应用。</p>
        <Field label="当前密码">
          <TextInput v-model="password" type="password" autocomplete="current-password" :disabled="busy" />
        </Field>
        <Field v-if="state.bound" label="动态码或一枚未使用的恢复码">
          <TextInput v-model="code" type="password" autocomplete="one-time-code" :disabled="busy" @enter="submit" />
        </Field>
      </template>
      <p v-if="error" class="field-error" role="alert">{{ error }}</p>
    </div>
    <template #footer>
      <Button :disabled="busy" @click="close">取消</Button>
      <Button v-if="state?.configured && state.installed" :variant="state.bound ? 'danger' : 'primary'" :loading="busy" :disabled="!ready" @click="submit">{{ label }}</Button>
    </template>
  </Modal>
  <!-- 验证器设置结束 -->
</template>

<style scoped>
/* 窄屏上允许长串折行。二维码保留白色底边，恢复码允许完整选中。 */
.factor-settings { display: grid; gap: 12px; grid-template-columns: minmax(0, 1fr); }
.factor-settings img { width: min(220px, 100%); justify-self: center; background: white; }
.factor-settings code { overflow-wrap: anywhere; user-select: text; text-align: center; font-size: 14px; color: var(--ink); }
.factor-settings p { line-height: 1.7; }
</style>
