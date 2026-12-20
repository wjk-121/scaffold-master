import { computed, nextTick, onBeforeUnmount, reactive, ref, watch, type Ref } from 'vue'
import { ApiError, authApi, authSession, type SetupState } from '@/api'
import { accountError, accountOf, mobileError, nameError, passwordError } from '@/utils/credentials'
import { login } from './auth'
import { nudgeInvalid } from './motion'
import { clearToasts, pushToast } from './toast'

export type AccessMode = 'password' | 'bark'
type Stage = 'loading' | 'offline' | 'waiting' | 'setup' | 'login'

// 将身份检查、输入校验和验证码计时封装在一起，换登录页布局时可以直接复用。
export function useAccess(card: Ref<HTMLElement | null>, onSuccess: () => Promise<void>) {
  const form = reactive({ name: '', username: '', password: '', confirmation: '', captcha: '', code: '' })
  const stage = ref<Stage>('loading')
  const mode = ref<AccessMode>('password')
  const barkAvailable = ref(false)
  const captcha = ref({ image: '', uuid: '' })
  const captchaLoading = ref(false)
  const submitting = ref(false)
  const sending = ref(false)
  const remember = ref(false)
  const busy = computed(() => submitting.value || sending.value)
  const isBark = computed(() => mode.value === 'bark' && stage.value === 'login')
  const isSetup = computed(() => stage.value === 'setup')
  const serverError = ref('')
  const denied = ref(false)
  const attempted = ref(false)
  const requested = ref(false)
  const remaining = ref(0)
  let timer = 0
  let sequence = 0

  // 只在本机开发服务器允许预览。预览不查询记住的账号，不请求后端，也不创建登录态。
  const sample = import.meta.env.DEV && ['127.0.0.1', 'localhost', '[::1]'].includes(location.hostname)
    ? new URLSearchParams(location.search).get('preview') : null
  const preview = import.meta.env.DEV && (sample === 'login' || sample === 'setup' || sample === 'waiting')

  // 首次设置不依赖任何外部推送。请求失败时绝不以空库处理。
  async function checkState(prefill = '') {
    stage.value = 'loading'
    serverError.value = ''
    try {
      const state: SetupState = preview
        ? { ready: sample === 'login', local: sample !== 'waiting', bark: true }
        : await authApi.setupState()
      if (typeof state.ready !== 'boolean' || typeof state.local !== 'boolean') throw new Error()
      barkAvailable.value = state.bark
      attempted.value = false
      stage.value = state.ready ? 'login' : state.local ? 'setup' : 'waiting'
      if (state.ready) {
        const saved = preview ? '' : authSession.account()
        form.username = prefill || saved
        remember.value = !!saved && saved === form.username
        await refreshCaptcha()
      }
    } catch (error) {
      stage.value = 'offline'
      serverError.value = error instanceof ApiError ? error.message : '暂时无法核实系统状态，请检查后台服务后重试。'
    }
  }

  // 换图时立即废弃旧标识，迟到的请求不能覆盖新图。
  async function refreshCaptcha() {
    const id = ++sequence
    form.captcha = ''
    captcha.value = { image: '', uuid: '' }
    if (preview) return
    captchaLoading.value = true
    try {
      const result = await authApi.captcha()
      if (!result.uuid || !result.image?.startsWith('data:image/png;base64,')) throw new Error()
      if (id === sequence) captcha.value = result
    } catch {
      if (id === sequence) pushToast('图形验证码加载失败，请点右侧重试', 'warning')
    } finally {
      if (id === sequence) captchaLoading.value = false
    }
  }

  // 对已经输入的内容即时反馈。空字段在提交时再提示，避免初次打开一片红色。
  const issues = computed(() => ({
    name: isSetup.value ? nameError(form.name) : '',
    username: isSetup.value ? mobileError(form.username) : accountError(form.username),
    password: !isBark.value ? passwordError(form.password) || (denied.value ? '请检查账号和密码' : '') : '',
    confirmation: isSetup.value && (!form.confirmation || form.confirmation !== form.password) ? '请确认两次密码一致' : '',
    captcha: !isSetup.value && !/^[a-zA-Z0-9]{4}$/.test(form.captcha) ? '仅限 4 位英文字母或数字' : '',
    code: isBark.value && !/^[0-9]{6}$/.test(form.code) ? '仅限 6 位数字' : '',
  }))
  function error(key: keyof typeof form) {
    const checked = key === 'captcha' && isBark.value ? requested.value : attempted.value
    return checked || form[key] || (requested.value && key === 'username') ? issues.value[key] : ''
  }
  async function invalid(keys: (keyof typeof form)[]) {
    const first = keys.find(key => issues.value[key])
    if (!first) return false
    pushToast(issues.value[first], 'warning')
    await nextTick()
    nudgeInvalid(card.value)
    return true
  }

  // 切换方式只保留账号。验证码倒计时不会因切换重置。
  function switchMode(next: AccessMode) {
    if (busy.value || next === mode.value) return
    mode.value = next
    attempted.value = requested.value = denied.value = false
    form.password = form.code = form.captcha = serverError.value = ''
  }
  watch([() => form.username, () => form.password], () => { denied.value = false })
  // 同步判断是否正在提交，避免自动清空验证码时抹掉刚返回的错误。
  watch(form, () => { if (!busy.value) serverError.value = '' }, { flush: 'sync' })
  watch(remember, value => { if (!preview && !value) authSession.rememberAccount('') })

  // 倒计时以实际时间为准，切换标签页后不会多等。发码和登录使用不同的验证码。
  async function sendCode() {
    if (!isBark.value || busy.value || remaining.value || captchaLoading.value) return
    requested.value = true
    if (await invalid(['username', 'captcha']) || busy.value) return
    if (preview) return pushToast('界面预览不会发送验证码', 'info')
    if (!captcha.value.uuid) return refreshCaptcha()
    sending.value = true
    try {
      await authApi.sendCode({ username: accountOf(form.username), captcha: form.captcha, captchaUuid: captcha.value.uuid })
      pushToast('若账号已绑定 Bark，请留意手机推送', 'info')
      const deadline = Date.now() + 120000
      remaining.value = 120
      timer = window.setInterval(() => {
        remaining.value = Math.max(0, Math.ceil((deadline - Date.now()) / 1000))
        if (!remaining.value) window.clearInterval(timer)
      }, 1000)
      card.value?.querySelector<HTMLInputElement>('input[name="code"]')?.focus()
    } catch (error) {
      pushToast(error instanceof ApiError ? error.message : '申请失败，请稍后重试或使用密码', 'warning')
    } finally {
      requested.value = false
      sending.value = false
      await refreshCaptcha()
    }
  }

  async function submit() {
    if (busy.value || !['login', 'setup'].includes(stage.value)) return
    attempted.value = true
    serverError.value = ''
    denied.value = false
    const fields: (keyof typeof form)[] = isSetup.value ? ['name', 'username', 'password', 'confirmation']
      : isBark.value ? ['username', 'code'] : ['username', 'password', 'captcha']
    if (await invalid(fields) || busy.value) return
    if (preview) return pushToast('界面预览不会提交任何数据', 'info')
    if (!isSetup.value && !isBark.value && !captcha.value.uuid) return refreshCaptcha()
    submitting.value = true
    const username = accountOf(form.username)
    try {
      if (isSetup.value) {
        await authApi.initialize({ name: form.name.trim(), phone: username, password: form.password, confirmation: form.confirmation })
        form.password = form.confirmation = form.name = ''
        clearToasts()
        pushToast('超级管理员已创建，请使用手机号登录')
        await checkState(username)
        return
      }
      await login(isBark.value ? { username, code: form.code } : {
        username, password: form.password, captcha: form.captcha, captchaUuid: captcha.value.uuid,
      }, remember.value)
      clearToasts()
      await onSuccess()
    } catch (error) {
      if (isSetup.value && error instanceof ApiError && error.code === 409) {
        form.password = form.confirmation = ''
        pushToast('管理员已设置，请直接登录', 'info')
        await checkState()
        return
      }
      serverError.value = error instanceof ApiError ? error.message : '请求未完成，请检查网络后重试'
      denied.value = !isSetup.value && !isBark.value && serverError.value.includes('密码')
      if (!isSetup.value && !isBark.value) void refreshCaptcha()
      if (isBark.value) form.code = ''
      // 请求结束后先恢复输入，再定位出错字段，禁用中的控件无法接收焦点。
      submitting.value = false
      await nextTick()
      nudgeInvalid(card.value)
    } finally {
      submitting.value = false
    }
  }

  onBeforeUnmount(() => { sequence++; window.clearInterval(timer) })
  return { form, mode, stage, preview, captcha, submitting, sending, busy, remember, remaining, isSetup, isBark,
    serverError, barkAvailable, captchaLoading, switchMode, error, checkState, refreshCaptcha, sendCode, submit }
}
