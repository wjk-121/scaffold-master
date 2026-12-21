<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import Icon from '@/components/Icon.vue'
import Button from '@/components/ui/Button.vue'
import Field from '@/components/ui/Field.vue'
import TextInput from '@/components/ui/TextInput.vue'
import Checkbox from '@/components/ui/Checkbox.vue'
import { authApi, portalApi } from '@/api'
import HumanChallenge from '@/components/business/HumanChallenge.vue'
import FactorPrompt from '@/components/business/FactorPrompt.vue'
import { accountOf } from '@/utils/credentials'
import PasswordField from '@/components/ui/PasswordField.vue'
import Segmented from '@/components/ui/Segmented.vue'
import { appearance, type ThemeMode } from '@/composables/appearance'
import { useAccess, type AccessMode } from '@/composables/access'
import NeuralNet from '@/components/NeuralNet.vue'
import { EASE, afterTwoFrames, gsap, motionSkipped, prefersReducedMotion, trackGlow } from '@/composables/motion'
import { APP } from '@/data'

const router = useRouter()
const route = useRoute()

const root = ref<HTMLElement | null>(null)
const card = ref<HTMLElement | null>(null)
const succeeded = ref(false)
const { form, mode, stage, preview, captcha, submitting, sending, busy, remember, remaining, isSetup, isBark,
  challengeOpen, continuing, passSeconds, challenge, passed, factorTicket, factorError, completeFactor, cancelFactor,
  serverError, barkAvailable, captchaLoading, switchMode, error, checkState, refreshCaptcha, sendCode, submit } = useAccess(card, enterShell)
const methods: { label: string; value: AccessMode }[] = [{ label: '密码登录', value: 'password' }, { label: 'Bark 验证码', value: 'bark' }]
const themes: { label: string; value: ThemeMode }[] = [
  { label: '明亮', value: 'light' }, { label: '暗黑', value: 'dark' }, { label: '跟随系统', value: 'auto' },
]
// 只有本机开发模式提供预览入口。切换场景重新加载页面，清空上个场景的输入。
const canPreview = import.meta.env.DEV && ['127.0.0.1', 'localhost', '[::1]'].includes(location.hostname)
const previews = [
  { key: 'login', label: '登录' },
  { key: 'setup', label: '首次设置' },
  { key: 'waiting', label: '等待页' },
]
const titles = { loading: '检查系统状态', offline: '暂时无法连接', waiting: '等待主机设置', setup: '创建超级管理员', login: '欢迎回来' }

/* ── 左侧仪表：实时时钟（秒针刻度逐格推进）与服务健康 ── */
const now = ref(new Date())
const health = ref<{ ok: boolean; latency: number | null }>({ ok: false, latency: null })
const clock = computed(() => now.value.toTimeString().slice(0, 8))
const dateLine = computed(() => {
  const d = now.value
  return `${d.getFullYear()}.${String(d.getMonth() + 1).padStart(2, '0')}.${String(d.getDate()).padStart(2, '0')} · ${'SUN MON TUE WED THU FRI SAT'.split(' ')[d.getDay()]}`
})
const TICKS = Array.from({ length: 60 }, (_, i) => {
  const a = (i / 60) * Math.PI * 2 - Math.PI / 2
  const major = i % 5 === 0
  return { i, x1: 50 + Math.cos(a) * (major ? 40 : 43), y1: 50 + Math.sin(a) * (major ? 40 : 43), x2: 50 + Math.cos(a) * 47, y2: 50 + Math.sin(a) * 47, major }
})
let clockTimer = 0

async function probeHealth() {
  const start = performance.now()
  try {
    const res = await portalApi.health()
    health.value = { ok: res.status === 'UP', latency: Math.round(performance.now() - start) }
  } catch {
    health.value = { ok: false, latency: null }
  }
}

/* ── 登录卡随指针轻倾（≤ 4°），离开回正；只在可悬停设备上启用 ── */
// 减少动效开启时立即回正，即使用户刚刚正在移动鼠标也不保持斜角。
const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)')
function onMotionChange() {
  if (!card.value || !reducedMotion.matches) return
  gsap.killTweensOf(card.value, 'rotationX,rotationY')
  gsap.set(card.value, { rotationX: 0, rotationY: 0 })
}
let tiltX: ((v: number) => void) | null = null
let tiltY: ((v: number) => void) | null = null
// 只有光标在文字编辑区内才暂停。主题按钮、登录方式、勾选框保留键盘焦点也能继续倾斜。
function editingText() {
  const active = document.activeElement
  return active instanceof HTMLElement && card.value?.contains(active) &&
    (active.matches('input:not([type="checkbox"]):not([type="radio"]), textarea') || active.isContentEditable)
}
function onTilt(event: PointerEvent) {
  if (!card.value || !tiltX || !tiltY || motionSkipped()) return
  // 输入或缩到单栏时保持卡片正对用户，防止光标和小字随鼠标倾斜。
  if (event.pointerType === 'touch' || window.innerWidth <= 960 || editingText()) return resetTilt()
  const r = card.value.getBoundingClientRect()
  const px = (event.clientX - r.left) / r.width - 0.5
  const py = (event.clientY - r.top) / r.height - 0.5
  tiltY(Math.max(-1, Math.min(1, px * 2)) * 4)
  tiltX(Math.max(-1, Math.min(1, py * 2)) * -3)
}
function resetTilt() {
  tiltX?.(0)
  tiltY?.(0)
}

/* ── 登录成功三拍：按钮收拢成圆（放）→ 对勾圆环描出（结）→ 进入外壳 ── */
const netBurst = ref(0)
async function playSuccess() {
  succeeded.value = true
  netBurst.value += 1
  await nextTick()
  const orb = card.value?.querySelector<HTMLElement>('.success-orb')
  if (!orb || motionSkipped()) return
  const ring = orb.querySelector<SVGCircleElement>('circle')
  const check = orb.querySelector<SVGPathElement>('path')
  await new Promise<void>((resolve) => {
    const tl = gsap.timeline({ onComplete: resolve })
    tl.fromTo(orb, { width: orb.parentElement!.clientWidth }, { width: 46, duration: 0.42, ease: EASE.swap })
    if (ring) tl.fromTo(ring, { strokeDashoffset: 126 }, { strokeDashoffset: 0, duration: 0.5, ease: EASE.reveal }, '-=0.08')
    if (check) tl.fromTo(check, { strokeDashoffset: 24 }, { strokeDashoffset: 0, duration: 0.32, ease: EASE.settle }, '-=0.22')
    tl.to(orb, { scale: 1.06, duration: 0.16, ease: 'power1.out' }).to(orb, { scale: 1, duration: 0.3, ease: EASE.settle })
  })
}

const CAPABILITIES = [
  { icon: 'role', title: '角色与按钮权限', desc: '菜单、按钮两级授权，前后端同一套权限码' },
  { icon: 'layers', title: '数据权限', desc: '全部 / 本部门及下级 / 本部门 / 本人' },
  { icon: 'log', title: '操作审计', desc: '登录日志与操作日志自动记录' },
  { icon: 'code', title: '代码生成', desc: '导入数据表，生成业务模块开发骨架' },
]

// 确认登录成功后再播放对勾。动态菜单加载失败时恢复提交按钮。
async function enterShell() {
  try {
    await playSuccess()
    const path = route.query.redirect
    const redirect = typeof path === 'string' && /^\/(?!\/)/.test(path) ? path : '/'
    await router.replace(redirect)
  } finally {
    succeeded.value = false
  }
}

/* ── 一次性开场：本次会话只播一次；任意点击或按键快进而不是硬切 ── */
const INTRO_KEY = 'scaffold.login-intro'
let intro: gsap.core.Timeline | null = null
const fastForward = () => intro?.timeScale(6)

function playIntro() {
  const el = root.value
  if (!el) return
  let seen = false
  try { seen = sessionStorage.getItem(INTRO_KEY) === '1' } catch { /* 忽略 */ }
  if (prefersReducedMotion() || document.hidden) {
    el.classList.add('is-entrance-ready')
    return
  }
  const q = (s: string) => el.querySelectorAll(s)
  intro = gsap.timeline({ paused: true, onComplete: () => { intro = null } })
  intro.set(['.login-brand', '.hero-line', '.cap-item', '.login-card', '.login-plate', '.login-dial'].flatMap(s => [...q(s)]), { opacity: 0, y: 16 })
  intro.set(q('.dial-tick'), { opacity: 0.15 })
  intro.add(() => el.classList.add('is-entrance-ready'))
  // 先对焦品牌 → 标题逐行落定 → 能力逐条接通 → 登录卡交付
  intro.to(q('.login-brand'), { opacity: 1, y: 0, duration: 0.7, ease: EASE.reveal }, 0)
  intro.to(q('.hero-line'), { opacity: 1, y: 0, duration: 0.9, ease: EASE.reveal, stagger: 0.08 }, 0.12)
  intro.to(q('.login-dial'), { opacity: 1, y: 0, duration: 0.9, ease: EASE.reveal }, 0.2)
  intro.to(q('.dial-tick'), { opacity: 1, duration: 0.3, ease: 'power1.out', stagger: { each: 0.008, from: 'start' } }, 0.3)
  intro.to(q('.cap-item'), { opacity: 1, y: 0, duration: 0.7, ease: EASE.reveal, stagger: { each: 0.06, from: 'start' } }, 0.36)
  intro.to(q('.login-plate'), { opacity: 1, y: 0, duration: 0.7, ease: EASE.reveal, stagger: 0.08 }, 0.5)
  intro.to(q('.login-card'), { opacity: 1, y: 0, duration: 0.8, ease: EASE.glide }, 0.22)
  intro.add(() => gsap.set(el.querySelectorAll('.login-brand, .hero-line, .cap-item, .login-plate, .login-dial'), { clearProps: 'transform' }))
  if (seen) intro.timeScale(2.4)
  try { sessionStorage.setItem(INTRO_KEY, '1') } catch { /* 忽略 */ }
  afterTwoFrames(() => intro?.play(0))
}

// 页面被切到后台时直接走完编排，避免停在隐藏帧
function onVisibility() {
  if (document.hidden && intro) intro.progress(1, false)
}

onMounted(() => {
  checkState()
  if (!preview) probeHealth()
  clockTimer = window.setInterval(() => { if (!document.hidden) now.value = new Date() }, 1000)
  if (card.value && window.matchMedia('(hover: hover)').matches) {
    tiltX = gsap.quickTo(card.value, 'rotationX', { duration: 0.6, ease: 'power3.out' })
    tiltY = gsap.quickTo(card.value, 'rotationY', { duration: 0.6, ease: 'power3.out' })
  }
  playIntro()
  window.addEventListener('pointerdown', fastForward, { once: true })
  window.addEventListener('keydown', fastForward, { once: true })
  reducedMotion.addEventListener('change', onMotionChange)
  window.addEventListener('resize', resetTilt)
  document.addEventListener('visibilitychange', onVisibility)
})
onBeforeUnmount(() => {
  window.clearInterval(clockTimer)
  window.removeEventListener('pointerdown', fastForward)
  window.removeEventListener('keydown', fastForward)
  reducedMotion.removeEventListener('change', onMotionChange)
  window.removeEventListener('resize', resetTilt)
  document.removeEventListener('visibilitychange', onVisibility)
  intro?.kill()
})
</script>

<template>
  <div ref="root" class="login">
    <!-- 品牌画布开始，介绍模板能力并展示主机状态 -->
    <section class="login-canvas" aria-label="系统介绍">
      <div class="canvas-grid" aria-hidden="true" />
      <div class="canvas-glow" aria-hidden="true" />
      <NeuralNet :burst-key="netBurst" />
      <div class="login-brand">
        <span class="brand-mark"><span class="brand-dot" /></span>
        <div>
          <div class="brand-name">{{ APP.name }}</div>
          <div class="brand-sub">{{ APP.subtitle }}</div>
        </div>
      </div>

      <div class="canvas-main">
        <div class="canvas-copy">
          <span class="eyebrow hero-line">通用后台底座 · {{ APP.version }}</span>
          <h1 class="login-title">
            <span class="hero-line">统一的后台底座，</span>
            <span class="hero-line">专注业务本身。</span>
          </h1>
          <p class="login-lead hero-line">用户、角色、菜单、部门、字典与审计开箱即用，新业务模块只需关注字段与流程。</p>
        </div>

        <!-- 实时时钟开始，秒针逐格点亮 -->
        <div class="login-dial" aria-hidden="true">
          <svg viewBox="0 0 100 100">
            <line
              v-for="t in TICKS"
              :key="t.i"
              :class="['dial-tick', { 'is-major': t.major, 'is-on': t.i <= now.getSeconds() }]"
              :x1="t.x1" :y1="t.y1" :x2="t.x2" :y2="t.y2"
            />
          </svg>
          <div class="dial-center">
            <span class="dial-time tnum">{{ clock }}</span>
            <span class="dial-date">{{ dateLine }}</span>
          </div>
        </div>
      </div>

      <!-- 实时时钟结束 -->
      <!-- 服务和功能概览开始 -->
      <div class="canvas-plates">
        <div class="login-plate is-health">
          <span class="eyebrow">服务状态</span>
          <span v-if="!preview" :class="['health-dot', { 'is-ok': health.ok }]" aria-hidden="true" />
          <b>{{ preview ? '界面预览' : health.ok ? '运行正常' : health.latency === null ? '连接中断' : '状态异常' }}</b>
          <span v-if="!preview" class="tnum plate-sub">{{ health.latency === null ? '—' : `${health.latency} ms` }}</span>
        </div>
        <ul class="login-plate cap-list">
          <li v-for="cap in CAPABILITIES" :key="cap.title" class="cap-item">
            <span class="cap-ico"><Icon :name="cap.icon" :size="16" /></span>
            <span>
              <span class="cap-title">{{ cap.title }}</span>
              <span class="cap-desc">{{ cap.desc }}</span>
            </span>
          </li>
        </ul>
      </div>
      <!-- 服务和功能概览结束 -->
      <div class="login-foot">{{ APP.copyright }}</div>
    </section>

    <!-- 品牌画布结束 -->

    <!-- 身份验证卡开始，初始化和日常登录共用外观 -->
    <section class="login-side" @pointermove="onTilt" @pointerleave="resetTilt" @focusin="editingText() && resetTilt()">
      <div ref="card" class="login-card m-float m-glow" role="region" aria-labelledby="login-heading" @pointermove="trackGlow">
        <span class="glow-layer" aria-hidden="true" />
        <div class="login-card-inner">
          <!-- 标题和外观设置开始 -->
          <div class="access-heading">
            <span class="eyebrow">{{ preview ? '本机预览' : APP.name }}</span>
            <Segmented v-model="appearance.theme" label="界面主题" :options="themes" />
          </div>
          <h2 id="login-heading" class="login-card-title">{{ titles[stage] }}</h2>
          <!-- 本机开发预览开始，预览链接不会在正式环境显示 -->
          <nav v-if="canPreview && (preview || stage === 'offline')" class="preview-notice" aria-label="界面预览">
            <span>{{ preview ? '仅预览，不提交' : '本机界面预览' }}</span>
            <a v-for="item in previews" :key="item.key" :href="'/login?preview=' + item.key" :aria-current="stage === item.key ? 'page' : undefined">{{ item.label }}</a>
          </nav>
          <!-- 本机开发预览结束 -->
          <p v-if="isSetup" class="login-card-sub">尚无超级管理员。此账号拥有全部管理权限，创建后无法在系统中删除或停用。</p>
          <p v-else-if="stage === 'login'" class="login-card-sub">{{ isBark ? '适用于已绑定 Bark 的普通账号，超管请用密码登录。' : '使用手机号、工作邮箱或管理员分配的账号登录。' }}</p>
          <!-- 标题和外观设置结束 -->

          <!-- 状态检查开始，无法核实身份时只提供重试入口 -->
          <div v-if="stage === 'loading'" class="access-check" role="status"><span class="spinner" /> 正在检查，请稍候…</div>
          <div v-else-if="stage === 'waiting' || stage === 'offline'" class="access-check" role="status">
            <p>{{ stage === 'offline' ? serverError : '请先在服务器本机创建超级管理员。设置完成后，可在这里登录。' }}</p>
            <Button icon="refresh" variant="primary" @click="checkState(); if (!preview) probeHealth()">重新检查</Button>
          </div>
          <!-- 状态检查结束 -->

          <form v-else :key="stage" class="login-form" novalidate @submit.prevent="submit">
            <!-- 登录方式和身份字段开始 -->
            <Segmented v-if="!isSetup && barkAvailable" :model-value="mode" :options="methods" label="登录方式" @update:model-value="switchMode" />
            <Field inline-error v-if="isSetup" label="姓名" required :error="error('name')" hint="最多 64 个字符，可用空格、间隔号或短横线">
              <TextInput v-model="form.name" name="name" :disabled="busy" icon="user" placeholder="例如 张明" autocomplete="name" :invalid="!!error('name')" />
            </Field>
            <Field inline-error :label="isSetup ? '手机号' : '登录账号'" required :error="error('username')"
              :hint="isSetup ? '11 位手机号，将作为登录账号' : '手机号可用空格或短横线分隔'">
              <TextInput v-model="form.username" name="username" :type="isSetup ? 'tel' : 'text'" :icon="isSetup ? 'phone' : 'user'"
                :placeholder="isSetup ? '请输入手机号' : '手机号、工作邮箱或用户名'" :disabled="busy" autocomplete="username" clearable :invalid="!!error('username')" />
            </Field>
            <!-- 登录方式和身份字段结束 -->

            <!-- 密码和确认密码开始 -->
            <PasswordField v-if="!isBark" v-model="form.password" :current="!isSetup" :disabled="busy" :error="error('password')" />
            <PasswordField v-if="isSetup" v-model="form.confirmation" label="确认密码" :match="form.password" :disabled="busy" :error="error('confirmation')" />
            <!-- 密码和确认密码结束 -->

            <!-- 图形验证和手机验证码开始，两种码分开核验 -->
            <Field inline-error v-if="!isSetup && !passSeconds" label="图形验证码" :required="!isBark" group :error="error('captcha')"
              :hint="isBark ? '申请推送前填写，点击图片换一张' : '不区分大小写，点击图片换一张'">
              <div class="captcha-row">
                <TextInput v-model="form.captcha" name="captcha" icon="shield" placeholder="4 位字符" autocomplete="off" :disabled="busy" :invalid="!!error('captcha')" />
                <button type="button" class="captcha-box m-groove" :disabled="captchaLoading || busy || preview" aria-label="更换图形验证码" @click="refreshCaptcha">
                  <span v-if="preview" class="captcha-code">A7K2</span>
                  <img v-else-if="captcha.image" :src="captcha.image" alt="图形验证码" />
                  <span v-else-if="captchaLoading" class="spinner" />
                  <span v-else>点击重试</span>
                </button>
              </div>
            </Field>
            <Button v-if="!isSetup && !preview && !passSeconds" icon="shield" size="sm" :disabled="busy || captchaLoading" @click="challenge()">使用拼图或图标验证</Button>
            <Button v-if="passSeconds" icon="check" size="sm" :disabled="busy" @click="refreshCaptcha">验证已通过 · {{ passSeconds }} 秒内有效 · 换回字符题</Button>
            <Field inline-error v-if="isBark" label="Bark 登录码" required group :error="error('code')" hint="推送中的 6 位数字，5 分钟内有效">
              <div class="captcha-row">
                <TextInput v-model="form.code" name="code" icon="bell" inputmode="numeric" placeholder="6 位数字" autocomplete="one-time-code" :invalid="!!error('code')" />
                <Button :loading="sending" loading-text="发送中" :disabled="!!remaining || busy || captchaLoading" @click="sendCode">{{ remaining ? remaining + ' 秒后重发' : '获取验证码' }}</Button>
              </div>
            </Field>
            <!-- 图形验证和手机验证码结束 -->

            <!-- 账号偏好与提交反馈开始 -->
            <div v-if="!isSetup" class="login-options">
              <Checkbox v-model="remember" label="记住登录账号" :disabled="busy" />
              <span class="soft">仅保存账号</span>
            </div>
            <p v-if="serverError" class="login-error" role="alert"><Icon name="alert" :size="15" />{{ serverError }}</p>
            <div class="login-submit-slot">
              <Button v-if="!succeeded" type="submit" variant="primary" block :loading="submitting" :loading-text="isSetup ? '正在创建超级管理员…' : '正在登录…'" class="login-submit" :disabled="busy || (!isBark && captchaLoading)">{{ isSetup ? '创建超级管理员' : '登录' }}</Button>
              <div v-else class="success-orb" role="status" aria-label="登录成功，正在进入">
                <svg width="30" height="30" viewBox="0 0 46 46" aria-hidden="true">
                  <circle cx="23" cy="23" r="20" stroke-dasharray="126" />
                  <path d="m15 23.5 5.5 5.5L31.5 18" stroke-dasharray="24" />
                </svg>
              </div>
            </div>
            <!-- 账号偏好与提交反馈结束 -->
          </form>
        </div>
      </div>
    </section>
    <!-- 身份验证卡结束 -->
    <!-- 安全验证开始。原登录预览不接触真实接口，人机题和账号动态码各自独立。 -->
    <HumanChallenge v-if="!preview" :open="challengeOpen" :source="authApi.challenge" :purpose="mode"
      :username="accountOf(form.username)" :continuing="continuing" @close="challengeOpen = false" @passed="passed" />
    <FactorPrompt :open="!!factorTicket" :busy="submitting" :error="factorError" @close="cancelFactor" @submit="completeFactor" />
    <!-- 安全验证结束 -->
  </div>
</template>
