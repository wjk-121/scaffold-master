<script setup lang="ts">
import { reactive, ref, watch } from 'vue'
import FormDialog from '@/components/business/FormDialog.vue'
import Field from '@/components/ui/Field.vue'
import PasswordField from '@/components/ui/PasswordField.vue'
import { passwordCharacterError, passwordError } from '@/utils/credentials'
import TextInput from '@/components/ui/TextInput.vue'
import { authApi } from '@/api'
import { pushToast, toastError } from '@/composables/toast'
import { useFormValidation } from '@/composables/formValidation'
import { required } from '@/utils/validate'

const props = defineProps<{ open: boolean }>()
const emit = defineEmits<{ (e: 'close'): void }>()

const form = reactive({ oldPassword: '', newPassword: '', confirmPassword: '' })
// 修改一项时保留其他字段的错误，原密码只作身份确认，继续兼容已登录的旧账号。
const { errors, reset, check } = useFormValidation(form, () => ({
  oldPassword: [required('请输入当前密码'), v => passwordCharacterError(String(v)) || undefined],
  newPassword: [required('请输入新密码'), v => passwordError(String(v)) || undefined,
    v => v === form.oldPassword ? '新密码不能和原密码相同' : undefined],
  confirmPassword: [required('请再次输入新密码'), v => v !== form.newPassword ? '两次输入的密码不一致' : undefined],
}))
const saving = ref(false)

watch(() => props.open, (open) => {
  // 关闭时也清空，避免下一次看到上一轮输入。
  Object.assign(form, { oldPassword: '', newPassword: '', confirmPassword: '' })
  reset()
})

async function submit() {
  if (saving.value) return
  if (!check()) return
  saving.value = true
  try {
    await authApi.changePassword({ oldPassword: form.oldPassword, newPassword: form.newPassword })
    pushToast('密码已修改，下次登录请使用新密码', 'ok')
    emit('close')
  } catch (error) {
    toastError(error, '密码修改失败')
  } finally {
    saving.value = false
  }
}
</script>

<template>
  <FormDialog :open="open" title="修改密码" :width="440" :saving="saving" submit-text="确认修改" @close="emit('close')" @submit="submit">
    <!-- 修改密码开始，当前密码兼容旧版账号，新密码使用统一规则 -->
    <Field label="当前密码" required :error="errors.oldPassword" hint="请输入本次登录使用的原密码" span>
      <TextInput v-model="form.oldPassword" type="password" placeholder="输入原密码" autocomplete="current-password" :invalid="!!errors.oldPassword" />
    </Field>
    <PasswordField v-model="form.newPassword" label="新密码" :error="errors.newPassword" />
    <PasswordField v-model="form.confirmPassword" label="确认新密码" :match="form.newPassword" :error="errors.confirmPassword" />
    <!-- 修改密码结束 -->
  </FormDialog>
</template>
