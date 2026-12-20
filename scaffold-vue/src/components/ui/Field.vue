<script setup lang="ts">
/* 表单字段。默认根节点是 <label>，点标题即可聚焦输入；
   内部放开关、勾选组这类自带 label 的控件时传 group，改用 role="group" 避免 label 嵌套。 */
import { provide, useId } from 'vue'

const props = defineProps<{
  label?: string
  required?: boolean
  error?: string
  hint?: string
  inlineError?: boolean
  wide?: boolean
  span?: boolean
  group?: boolean
}>()

// 同一个字段的标题、说明和错误都由输入框引用，便于读屏和键盘访问。
const labelId = useId()
provide('fieldInfo', {
  label: () => props.label ? labelId : undefined,
  description: () => [props.hint && labelId + '-hint', props.error && labelId + '-error'].filter(Boolean).join(' ') || undefined,
  required: () => props.required,
})
</script>

<template>
  <component
    :is="group ? 'div' : 'label'"
    :class="['field', wide && 'is-wide', span && 'span-2']"
    :role="group ? 'group' : undefined"
    :aria-labelledby="group && label ? labelId : undefined"
  >
    <span v-if="label" class="field-heading">
      <span :id="labelId" class="field-label">{{ label }}<span v-if="required" class="req" aria-hidden="true">*</span></span>
      <span v-if="inlineError && error" :id="labelId + '-error'" class="field-error" role="alert">{{ error }}</span>
    </span>
    <slot />
    <!-- 提示与错误开始，校验失败时仍然保留格式说明 -->
    <span v-if="hint || (!inlineError && error)" class="field-notes">
      <span v-if="hint" :id="labelId + '-hint'" class="field-hint">{{ hint }}</span>
      <span v-if="!inlineError && error" :id="labelId + '-error'" class="field-error" role="alert">{{ error }}</span>
    </span>
    <!-- 提示与错误结束 -->
  </component>
</template>
