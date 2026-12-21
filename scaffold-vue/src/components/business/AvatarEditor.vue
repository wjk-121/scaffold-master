<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, ref, watch } from 'vue'
import { Button, Modal } from '@/components/ui'

// 选择原图与提交裁剪结果分开。父组件只收到正方形 JPEG，取消不会修改原头像。
const props = defineProps<{ open: boolean; saving: boolean }>()
const emit = defineEmits<{ (e: 'close'): void; (e: 'save', data: string): void }>()
const input = ref<HTMLInputElement>()
const canvas = ref<HTMLCanvasElement>()
const zoom = ref(1)
const x = ref(50)
const y = ref(50)
const error = ref('')
const ready = ref(false)
const loading = ref(false)
let bitmap: ImageBitmap | undefined
let generation = 0

// 以短边铺满正方形，再根据剩余空间平移。0 和 100 分别落到两端，不会裁出空白边。
const crop = computed(() => [zoom.value, x.value, y.value])
function draw() {
  const ctx = canvas.value?.getContext('2d')
  if (!ctx || !bitmap) return
  const side = Math.min(bitmap.width, bitmap.height) / zoom.value
  ctx.fillStyle = '#fff' // JPEG 不支持透明，透明区域统一铺白底
  ctx.fillRect(0, 0, 256, 256)
  ctx.drawImage(bitmap, (bitmap.width - side) * x.value / 100, (bitmap.height - side) * y.value / 100,
    side, side, 0, 0, 256, 256)
}
watch(crop, draw)

// 按图片自身的分块边界检查动画标志，避免将压缩数据里偶然出现的同名字符串误判为动画。
function animated(bytes: DataView, png: boolean) {
  for (let pos = png ? 8 : 12; pos + 8 <= bytes.byteLength;) {
    const length = bytes.getUint32(pos + (png ? 0 : 4), !png)
    const type = bytes.getUint32(pos + (png ? 4 : 0))
    if (png ? type === 0x6163544c : type === 0x414e494d) return true // acTL 或 ANIM
    pos += length + (png ? 12 : 8 + length % 2)
  }
  return false
}

function reset() {
  generation++
  bitmap?.close()
  bitmap = undefined
  ready.value = loading.value = false
  error.value = ''
  zoom.value = 1
  x.value = y.value = 50
}
watch(() => props.open, reset)
onBeforeUnmount(reset)

async function choose() {
  const file = input.value?.files?.[0]
  if (!file) return
  input.value!.value = ''
  reset()
  const version = generation
  if (file.size > 2 * 1024 * 1024) { error.value = '请选择不超过 2 MB 的图片'; return }
  loading.value = true
  try {
    const bytes = new DataView(await file.arrayBuffer())
    const png = file.type === 'image/png' && bytes.getUint32(0) === 0x89504e47
    const webp = file.type === 'image/webp' && bytes.getUint32(0) === 0x52494646 && bytes.getUint32(8) === 0x57454250
    const jpeg = file.type === 'image/jpeg' && bytes.getUint16(0) === 0xffd8
    if (!(jpeg || png || webp) || (!jpeg && animated(bytes, png))) throw new Error()
    const image = await createImageBitmap(file)
    if (version !== generation) { image.close(); return }
    bitmap = image
    ready.value = true
    await nextTick()
    draw()
  } catch {
    if (version === generation) error.value = '无法使用此图片，请选择静态 PNG、JPG 或 WebP'
  } finally {
    if (version === generation) loading.value = false
  }
}
function save() {
  if (ready.value && canvas.value) emit('save', canvas.value.toDataURL('image/jpeg', 0.9))
}
</script>

<template>
  <!-- 头像裁剪开始。滑条支持键盘，圆形预览与顶栏使用相同的可见区域。 -->
  <Modal :open="open" title="更换头像" sub="静态 PNG、JPG 或 WebP，最大 2 MB" :width="440" @close="!saving && emit('close')">
    <div class="crop-controls">
      <input ref="input" type="file" hidden accept="image/png,image/jpeg,image/webp" @change="choose" />
      <Button icon="upload" :loading="loading" :disabled="saving" @click="input?.click()">{{ ready ? '重新选择' : '选择图片' }}</Button>
      <p v-if="error" class="field-error" role="alert">{{ error }}</p>
      <template v-if="ready">
        <canvas ref="canvas" width="256" height="256" aria-label="头像预览" />
        <label>缩放<input v-model.number="zoom" type="range" min="1" max="3" step="0.02" /></label>
        <label>横向<input v-model.number="x" type="range" min="0" max="100" /></label>
        <label>纵向<input v-model.number="y" type="range" min="0" max="100" /></label>
      </template>
    </div>
    <template #footer>
      <Button :disabled="saving" @click="emit('close')">取消</Button>
      <Button variant="primary" :disabled="!ready" :loading="saving" @click="save">保存头像</Button>
    </template>
  </Modal>
  <!-- 头像裁剪结束 -->
</template>

<style scoped>
/* 原图以 256 像素导出，预览缩到 180 像素给窄屏和滑条留出空间。 */
.crop-controls { display: grid; gap: 12px; }
.crop-controls canvas { border-radius: 50%; width: min(180px, 100%); justify-self: center; }
.crop-controls label { display: flex; align-items: center; gap: 12px; }
.crop-controls input[type=range] { flex: 1; min-width: 0; accent-color: var(--blue); }
</style>
