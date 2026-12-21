<script setup lang="ts">
import { nextTick, ref } from 'vue'
import { nudgeInvalid } from '@/composables/motion'
import Modal from '@/components/ui/Modal.vue'
import Button from '@/components/ui/Button.vue'

/* 表单弹窗：两列网格 + 取消 / 保存。页面只写字段与校验。 */
const props = withDefaults(defineProps<{
  open: boolean
  title: string
  sub?: string
  width?: number
  saving?: boolean
  submitText?: string
}>(), {
  width: 620,
  submitText: '保存',
})
const emit = defineEmits<{ (e: 'close'): void; (e: 'submit'): void }>()
const form = ref<HTMLFormElement | null>(null)

// 点击页脚和按回车使用同一条校验路径，先由页面标出错误，再聚焦首个错误字段。
async function submit() {
  if (props.saving) return
  emit('submit')
  await nextTick()
  nudgeInvalid(form.value)
}
</script>

<template>
  <Modal :open="open" :title="title" :sub="sub" :width="width" @close="emit('close')">
    <!-- 表单字段开始 -->
    <form ref="form" class="form-grid" novalidate @submit.prevent="submit">
      <slot />
      <button type="submit" hidden aria-hidden="true" tabindex="-1" />
    </form>
    <!-- 表单字段结束 -->
    <slot name="extra" />
    <template #footer>
      <Button variant="ghost" @click="emit('close')">取消</Button>
      <Button variant="primary" :loading="saving" :loading-text="submitText === '保存' ? '正在保存…' : '正在提交…'" @click="submit">{{ submitText }}</Button>
    </template>
  </Modal>
</template>
