<script setup lang="ts">
import { computed, ref } from 'vue'
import Field from './Field.vue'
import TextInput from './TextInput.vue'
import PasswordStrength from './PasswordStrength.vue'
import { passwordError, passwordHint } from '@/utils/credentials'

const model = defineModel<string>({ required: true })
const props = defineProps<{
  label?: string
  error?: string
  current?: boolean
  match?: string
  disabled?: boolean
}>()
const touched = ref(false)
// 登录与设置密码共享显隐、规则和强度。再次输入只比对两次内容，不重复显示强度条。
const issue = computed(() => {
  if (props.error) return props.error
  if (!model.value && !touched.value) return ''
  if (props.match !== undefined) return !model.value ? '请再输入一次密码' : model.value !== props.match ? '两次密码不一致' : ''
  return passwordError(model.value)
})
</script>

<template>
  <!-- 密码字段开始，输入和确认使用浏览器可识别的自动填充标识 -->
  <Field class="password-field" inline-error :label="label || '密码'" required span :error="issue"
    :hint="match === undefined ? passwordHint : (model && model === match ? '两次密码一致' : '请再输入一次相同的密码')">
    <TextInput v-model="model" type="password" icon="lock" :invalid="!!issue" :disabled="disabled"
      :name="current ? 'password' : match === undefined ? 'new-password' : 'confirm-password'"
      :placeholder="match !== undefined ? '再次输入密码' : current ? '输入密码' : '设置 8–16 位密码'"
      :autocomplete="current ? 'current-password' : 'new-password'" @focusout="touched = true" />
    <PasswordStrength v-if="match === undefined" :value="model" />
  </Field>
  <!-- 密码字段结束 -->
</template>
