<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { ApiError, type authApi, type HumanMode, type HumanQuestion } from '@/api'
import { useResource } from '@/composables/task'
import { Button, Modal, Segmented, TaskStatus } from '@/components/ui'

const props = defineProps<{
  open: boolean
  source: typeof authApi.challenge
  username: string
  purpose: 'password' | 'bark'
  continuing: boolean
}>()
const emit = defineEmits<{ (e: 'close'): void; (e: 'passed', pass: string): void }>()
const options: Array<{ label: string; value: HumanMode }> = [
  { label: '滑动拼图', value: 'slider' }, { label: '图标点选', value: 'select' }, { label: '顺序点选', value: 'order' },
]
const mode = ref<HumanMode>('slider')
const position = ref(0)
const picks = ref<number[]>([])
const checking = ref(false)
const error = ref('')
const { data: question, task, load } = useResource<HumanQuestion>()
const ready = computed(() => mode.value === 'slider' ? position.value > 0 :
  mode.value === 'order' ? picks.value.length === 3 : picks.value.length > 0)
const hint = computed(() => !props.continuing ? '通过后返回表单，仍需主动提交' :
  props.purpose === 'bark' ? '通过后继续申请 Bark 登录码' : '通过后继续本次登录')

// 每次换题都清空位置和点选。用新的读取编号防止前一题的慢响应覆盖当前题。
let round = 0
function change(next: HumanMode, keepError = false) {
  if (checking.value) return
  dragging = false
  mode.value = next
  if (!keepError) error.value = ''
  position.value = 0
  picks.value = []
  load(signal => props.source.load(next, signal), ++round)
}
let dragging = false
watch(() => props.open, value => {
  if (value) change(window.matchMedia('(pointer: coarse)').matches ? 'select' : 'slider')
  else { round++; task.reset() }
}, { immediate: true })

function select(index: number) {
  if (checking.value) return
  const found = picks.value.indexOf(index)
  if (found >= 0) picks.value.splice(found, 1)
  else if (mode.value !== 'order' || picks.value.length < 3) picks.value.push(index)
}

async function check() {
  if (!question.value || checking.value || !ready.value || task.loading) return
  const current = round
  const answer = mode.value === 'slider' ? String(position.value)
    : (mode.value === 'order' ? picks.value : [...picks.value].sort((a, b) => a - b)).join('')
  checking.value = true
  error.value = ''
  try {
    const pass = await props.source.verify(question.value.id, answer, props.purpose, props.username)
    if (current === round && props.open) emit('passed', pass)
  } catch (reason) {
    if (current !== round) return
    error.value = reason instanceof ApiError ? reason.message : '验证没有完成，请重新操作'
    checking.value = false
    change(mode.value, true)
  } finally {
    checking.value = false
  }
}

// 原图宽 320，图块宽 48。原生滑条支持键盘微调。只有完整松开触点才自动提交。
function release() {
  if (!dragging) return
  dragging = false
  check()
}
function interrupted() { dragging = false; position.value = 0 }
</script>

<template>
  <!-- 验证弹窗开始。关闭回到原表单，明确区分主动核验和自动继续提交。 -->
  <Modal :open="open" title="安全验证" :sub="hint" :width="410" @close="!checking && emit('close')">
    <div class="human-check">
      <Segmented :model-value="mode" :options="options" label="验证方式" @update:model-value="change" />
      <TaskStatus :task="task" label="验证题" />
      <div v-if="error" class="field-error" role="alert">{{ error }}</div>
      <template v-if="question && !task.loading && !task.error">
        <strong>{{ question.prompt }}</strong>
        <!-- 拼图开始。独立图块紧跟滑条，原图与响应式宽度使用同一比例。 -->
        <template v-if="mode === 'slider'">
          <div class="human-puzzle">
            <img :src="question.image" alt="拼图背景" draggable="false" />
            <img class="human-piece" :src="question.piece" :style="{ left: position / 320 * 100 + '%' }" alt="" draggable="false" />
          </div>
          <input v-model.number="position" class="human-slider" type="range" min="0" max="272" step="1"
            aria-label="拼图横向位置" :disabled="checking" @pointerdown="dragging = true" @pointerup="release"
            @pointercancel="interrupted" @lostpointercapture="dragging && interrupted()" @blur="dragging && interrupted()" @keydown.enter.prevent="check" />
          <div class="human-tools">
            <Button size="sm" :disabled="checking || position <= 0" @click="position--">向左</Button>
            <span class="soft">松开滑块自动验证</span>
            <Button size="sm" :disabled="checking || position >= 272" @click="position++">向右</Button>
          </div>
        </template>
        <!-- 拼图结束 -->
        <!-- 点选开始。顺序题用数字标记先后，普通题只看所选格子集合。 -->
        <template v-else>
          <div class="human-icons">
            <img :src="question.image" alt="九宫格图案" draggable="false" />
            <button v-for="n in 9" :key="n" type="button" :aria-label="'第 ' + n + ' 格'" :disabled="checking"
              :aria-pressed="picks.includes(n - 1)" @click="select(n - 1)">
              <span v-if="picks.includes(n - 1)">{{ mode === 'order' ? picks.indexOf(n - 1) + 1 : '✓' }}</span>
            </button>
          </div>
          <div class="human-tools">
            <span role="status">已选 {{ picks.length }} 个</span>
            <Button size="sm" :disabled="checking || !picks.length" @click="picks.pop()">撤销上一步</Button>
            <Button size="sm" :disabled="checking || !picks.length" @click="picks = []">清空</Button>
          </div>
        </template>
        <!-- 点选结束 -->
      </template>
    </div>
    <template #footer>
      <Button variant="text" size="sm" :disabled="checking" @click="emit('close')">用字符题</Button>
      <Button size="sm" :disabled="checking || task.loading" @click="change(mode)">换一题</Button>
      <Button variant="primary" size="sm" :loading="checking" :disabled="!ready || !question || task.loading" @click="check">
        {{ mode === 'slider' ? '确认位置' : '确认验证' }}
      </Button>
    </template>
  </Modal>
  <!-- 验证弹窗结束 -->
</template>

<style scoped>
/* 弹窗宽度由公共 Modal 控制。原图按比例缩放，图标题在手机也保持正方形触控区。 */
.human-check { display: grid; gap: 12px; grid-template-columns: minmax(0, 1fr); }
.human-check :deep(.segmented) { justify-self: center; }
.human-puzzle, .human-icons { position: relative; overflow: hidden; border-radius: var(--r-sm); }
.human-puzzle { aspect-ratio: 2; }
.human-puzzle img, .human-icons img { width: 100%; user-select: none; pointer-events: none; }
.human-puzzle .human-piece { width: 15%; position: absolute; top: 0; }
.human-slider { width: 100%; height: 48px; accent-color: var(--blue); touch-action: none; margin: 0; cursor: grab; }
.human-tools { display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 6px; }
.human-icons { display: grid; grid-template-columns: repeat(3, 1fr); width: min(100%, 288px); margin: auto; aspect-ratio: 1; }
.human-icons img { position: absolute; inset: 0; }
.human-icons button { position: relative; border: 2px solid var(--surface-solid); }
.human-icons button[aria-pressed=true] { border-color: var(--blue); background: var(--blue-soft); }
.human-icons span { position: absolute; top: 3px; right: 3px; background: var(--blue); color: white; border-radius: 50%; width: 20px; line-height: 20px; }
:global(.modal:has(.human-check) .modal-foot) { flex-wrap: wrap; }
@media (max-width: 450px) {
  .human-check :deep(.segmented button) { padding-inline: 6px; }
  :global(.overlay:has(.human-check)) { align-items: end; padding-bottom: max(12px, env(safe-area-inset-bottom)); }
}
</style>
