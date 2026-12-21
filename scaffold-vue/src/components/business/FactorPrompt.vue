<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { Button, Field, Modal, Segmented, TextInput } from '@/components/ui'

// 登录第二步。验证器动态码和一次性恢复码只交给专门的登录核验接口。
const props = defineProps<{ open: boolean; busy: boolean; error: string }>()
const emit = defineEmits<{ (e: 'close'): void; (e: 'submit', code: string): void }>()
const mode = ref('code')
const code = ref('')
const options = [{ value: 'code', label: '动态码' }, { value: 'recovery', label: '恢复码' }]
const valid = computed(() => mode.value === 'code' ? /^\d{6}$/.test(code.value.trim())
  : /^[0-9a-f]{24}$/i.test(code.value.replace(/-/g, '').trim()))
watch(() => props.open, () => { code.value = ''; mode.value = 'code' })
watch(mode, () => { code.value = '' })
function submit() {
  if (props.busy || !valid.value) return
  emit('submit', code.value.trim())
  code.value = ''
}
</script>

<template>
  <!-- 动态码核对开始。取消返回登录页，不保留刚才填写的验证码。 -->
  <Modal :open="open" title="账号二次验证" sub="请在 2 分钟内完成核验，取消后需重新登录。" :width="430" @close="!busy && emit('close')">
    <div class="factor-prompt">
      <Segmented v-model="mode" :options="options" label="账号验证方式" />
      <Field :label="mode === 'code' ? '验证器中的 6 位动态码' : '一枚未使用的恢复码'" :error="error"
        :hint="mode === 'code' ? '请打开验证器应用查看，不是 Bark 登录码。' : '成功后这枚恢复码立即失效。'">
        <TextInput v-model="code" :disabled="busy" :inputmode="mode === 'code' ? 'numeric' : 'text'"
          :type="mode === 'code' ? 'text' : 'password'" autocomplete="one-time-code" @enter="submit" />
      </Field>
    </div>
    <template #footer>
      <Button :disabled="busy" @click="emit('close')">取消</Button>
      <Button variant="primary" :loading="busy" :disabled="!valid" @click="submit">验证并登录</Button>
    </template>
  </Modal>
  <!-- 动态码核对结束 -->
</template>

<style scoped>
/* 沿用表单间距，输入框占满可用宽度，便于粘贴恢复码。 */
.factor-prompt { display: grid; gap: 16px; grid-template-columns: minmax(0, 1fr); }
</style>
