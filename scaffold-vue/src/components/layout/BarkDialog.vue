<script setup lang="ts">
import { computed, nextTick, ref, watch } from 'vue'
import { barkKeyError, passwordCharacterError } from '@/utils/credentials'
import { nudgeInvalid } from '@/composables/motion'
import { authApi, type BarkSettings, type BarkChange } from '@/api'
import { confirm } from '@/composables/confirm'
import { pushToast, toastError } from '@/composables/toast'
import Button from '@/components/ui/Button.vue'
import Field from '@/components/ui/Field.vue'
import Modal from '@/components/ui/Modal.vue'
import TextInput from '@/components/ui/TextInput.vue'

const props = defineProps<{ open: boolean }>()
const emit = defineEmits<{ (e: 'close'): void }>()
const settings = ref<BarkSettings>()
const key = ref('')
const password = ref('')
const pending = ref('')
const error = ref('')
const fields = ref<HTMLElement | null>(null)
const attempted = ref<BarkChange['action']>()

// 测试可以沿用已绑定设备，保存必须提供新标识。关闭只核对本人密码。
const keyIssue = computed(() => {
  if (attempted.value === 'remove') return ''
  if (key.value || attempted.value === 'save' || (attempted.value === 'test' && !settings.value?.mask)) return barkKeyError(key.value)
  return ''
})
const passwordIssue = computed(() => passwordCharacterError(password.value) ||
  (attempted.value && !password.value ? '请先输入当前密码确认身份' : ''))
watch(key, () => { if (attempted.value === 'remove') attempted.value = undefined })

// 开关弹窗都清空敏感字段，已存设备只显示末四位。慢请求不能覆盖下一次打开的状态。
watch(() => props.open, async (open, _, onCleanup) => {
  attempted.value = undefined
  key.value = password.value = error.value = ''
  settings.value = undefined
  if (!open) return
  let active = true
  onCleanup(() => { active = false })
  try {
    const data = await authApi.barkSettings()
    if (active) settings.value = data
  } catch {
    if (active) error.value = '暂时无法读取推送设置，请稍后重新打开。'
  }
})

async function change(action: BarkChange['action']) {
  if (pending.value) return
  attempted.value = action
  if (keyIssue.value || passwordIssue.value) {
    pushToast(keyIssue.value || passwordIssue.value, 'warning')
    await nextTick()
    nudgeInvalid(fields.value)
    return
  }
  if (action === 'remove' && !await confirm({ title: '关闭 Bark 推送', message: '关闭后，旧设备的登录码立即失效。仍可使用密码登录。', danger: true, confirmText: '确认关闭' })) return
  pending.value = action
  try {
    settings.value = await authApi.updateBark({ action, password: password.value, key: action === 'remove' ? '' : key.value.trim() })
    if (action !== 'test') key.value = ''
    pushToast({ save: '已保存 Bark 设备', test: 'Bark 已接收测试请求，请在手机上确认', remove: '已关闭 Bark 推送' }[action])
  } catch (e) {
    toastError(e, '操作未完成，请稍后重试')
  } finally {
    attempted.value = undefined
    password.value = pending.value = ''
  }
}
</script>

<template>
  <Modal :open="open" title="Bark 推送" sub="个人设备设置" :width="490" @close="!pending && emit('close')">
    <!-- 推送状态和设备设置开始 -->
    <p v-if="!settings" role="status">{{ error || '正在读取设备设置…' }}</p>
    <div v-else ref="fields" class="form-grid">
      <p class="span-2">当前设备 · {{ settings.mask || '未绑定' }}</p>
      <p v-if="!settings.local" class="span-2">请在服务器本机登录后配置或测试设备。</p>
      <p v-else-if="!settings.enabled" class="span-2">服务器尚未启用 Bark，请使用密码登录。</p>
      <template v-else>
        <Field label="Bark Key" span :error="keyIssue" hint="设备标识为 8–128 位字母、数字、下划线或短横线，也可粘贴官方地址。留空可测试已绑定设备。">
          <TextInput v-model="key" :invalid="!!keyIssue" type="password" placeholder="https://api.day.app/设备标识" autocomplete="off" :disabled="!!pending" />
        </Field>
        <Field label="当前密码" span required :error="passwordIssue" hint="修改、关闭和测试均需本人确认。测试不会保存修改。">
          <TextInput v-model="password" :invalid="!!passwordIssue" type="password" placeholder="输入当前登录密码" autocomplete="current-password" :disabled="!!pending" />
        </Field>
      </template>
    </div>
    <!-- 推送状态和设备设置结束 -->
    <!-- 设备操作开始 -->
    <template v-if="settings?.enabled && settings.local" #footer>
      <Button v-if="settings.mask" variant="ghost" danger :disabled="!!pending" @click="change('remove')">关闭推送</Button>
      <Button :loading="pending === 'test'" :disabled="!!pending" @click="change('test')">测试推送</Button>
      <Button variant="primary" :loading="pending === 'save'" :disabled="!!pending" @click="change('save')">保存</Button>
    </template>
    <!-- 设备操作结束 -->
  </Modal>
</template>
