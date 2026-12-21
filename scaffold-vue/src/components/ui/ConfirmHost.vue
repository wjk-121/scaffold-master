<script setup lang="ts">
import { computed, nextTick, ref, shallowRef, watch } from 'vue'
import Icon from '@/components/Icon.vue'
import Modal from './Modal.vue'
import Button from './Button.vue'
import Checkbox from './Checkbox.vue'
import Field from './Field.vue'
import TextInput from './TextInput.vue'
import { pendingConfirm, settleConfirm } from '@/composables/confirm'

// 沿用同一层弹窗，第二步只切换内容。退场时保留上一份文字，重新打开时清空核对结果。
const state = shallowRef(pendingConfirm.value)
const second = ref(false)
const checked = ref(false)
const input = ref('')
const body = ref<HTMLElement | null>(null)
const danger = computed(() => state.value?.level === 'danger' || state.value?.level === 'critical')
const notice = computed(() => state.value?.level === 'notice')
const ready = computed(() => state.value?.phrase ? input.value === state.value.phrase : checked.value)

function showStep(final: boolean) {
  second.value = final
  input.value = ''
  checked.value = false
  nextTick(() => {
    const panel = body.value?.closest('.modal')
    panel?.querySelector('.modal-body')?.scrollTo(0, 0)
    // 危险按钮从不默认聚焦，防止快速连按回车直接提交。输入框继续使用原有中文输入法处理。
    panel?.querySelector<HTMLElement>(final ? '.confirm-proof input' : '[autofocus]')?.focus({ preventScroll: !final })
  })
}

watch(pendingConfirm, value => {
  if (!value) return
  state.value = value
  showStep(false)
})

function accept() {
  if (state.value !== pendingConfirm.value) return
  if (state.value?.level === 'critical' && !second.value) return showStep(true)
  if (second.value && !ready.value) return
  settleConfirm(true, state.value, state.value?.phrase ? input.value : checked.value)
}
</script>

<template>
  <!-- 确认框开始。沿用原弹窗的焦点管理、关闭按钮和 Esc，重要操作点击遮罩不会提交 -->
  <Modal :open="!!pendingConfirm" :title="(second ? '再次确认 · ' : '') + (state?.title ?? '')"
    :width="state?.changes?.length ? 580 : 460" :close-on-overlay="!danger" @close="settleConfirm(false, state)">
    <!-- 影响说明与对象开始 -->
    <div ref="body" class="confirm-body">
      <span :class="['confirm-icon', danger && 'is-danger']"><Icon :name="danger ? 'alert' : 'info'" :size="18" /></span>
      <p class="confirm-text">{{ state?.message }}</p>
    </div>
    <div v-if="state?.targets?.length" class="confirm-targets">
      <strong>{{ state.targets.length === 1 ? '操作范围' : '操作对象（' + state.targets.length + ' 项）' }}</strong>
      <ul><li v-for="(target, i) in state.targets" :key="i">{{ target }}</li></ul>
    </div>
    <!-- 影响说明与对象结束 -->

    <!-- 差异清单开始。按字段列出新旧值，仅展示业务页明确允许显示的内容 -->
    <table v-if="state?.changes?.length" class="confirm-diff">
      <thead><tr><th scope="col">变更项</th><th scope="col">修改前</th><th scope="col">修改后</th></tr></thead>
      <tbody>
        <tr v-for="(item, i) in state.changes" :key="i">
          <th scope="row">{{ item.label }}</th><td>{{ item.before }}</td><td>{{ item.after }}</td>
        </tr>
      </tbody>
    </table>
    <!-- 差异清单结束 -->

    <!-- 二次核对开始。清空时完整匹配提示文字，普通批量删除勾选后才可执行 -->
    <div v-if="second" class="confirm-proof">
      <Field v-if="state?.phrase" :label="'请输入「' + state.phrase + '」'" required
        :error="input && !ready ? '输入内容与提示文字不一致' : ''">
        <TextInput v-model="input" autocomplete="off" :invalid="!!input && !ready" placeholder="输入上方引号内的文字" />
      </Field>
      <Checkbox v-else v-model="checked" label="已核对以上对象，了解此操作无法撤销" />
    </div>
    <!-- 二次核对结束 -->
    <template #footer>
      <Button v-if="!notice" variant="ghost" :autofocus="danger" @click="settleConfirm(false, state)">取消</Button>
      <Button v-if="second" variant="secondary" @click="showStep(false)">上一步</Button>
      <Button :key="second ? 'execute' : 'review'" :variant="danger ? 'danger' : 'primary'" :autofocus="!danger" :disabled="second && !ready" @click="accept">
        {{ state?.level === 'critical' && !second ? '继续核对' : state?.confirmText ?? '确定' }}
      </Button>
    </template>
  </Modal>
  <!-- 确认框结束 -->
</template>
