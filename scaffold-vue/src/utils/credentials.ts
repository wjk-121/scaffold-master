/** 登录、初始化、修改及重置密码共用。按完整字符计数，粘贴超长内容时保留原文供用户修改。 */
export const passwordHint = '8–16 位，不含空白，建议混合字母、数字和符号'
export const phonePattern = /^1[3-9]\d{9}$/
export const lengthOf = (value: string) => Array.from(value).length

// 避免看不见的分隔、方向控制或无效字符使账号看起来一样。多行备注单独允许换行和制表。
export const hiddenCharacter = /[\p{Cc}\p{Cs}\u200B\u200E\u200F\u2028-\u202E\u2060\u2066-\u2069\uFEFF]/u
const separatedMobile = /^1[3-9]\d[ -]?\d{4}[ -]?\d{4}$/

// 仅手机号识别常见的 3-4-4 分组。不能误改带短横线的用户名或邮箱。
export function accountOf(value: string) {
  const raw = value.trim()
  return separatedMobile.test(raw) ? raw.replace(/[ -]/g, '') : raw
}

export function mobileError(value: string) {
  return !hiddenCharacter.test(value) && separatedMobile.test(value.trim()) ? '' : '请输入有效的 11 位手机号'
}

// 邮箱只接受工作账号常用写法。检查每段域名，避免连续点、首尾短横线或多写一个 @。
export function emailError(value: string) {
  const raw = value.trim()
  if (hiddenCharacter.test(value) || raw.length > 128 || !/^[A-Za-z0-9_+%-]+(?:\.[A-Za-z0-9_+%-]+)*@[A-Za-z0-9.-]+$/.test(raw)) return '请检查邮箱，例如 name@example.com'
  const [local, host] = raw.split('@')
  const parts = host.split('.')
  if (local.length > 64) return '邮箱 @ 前最多 64 个字符'
  if (parts.length < 2 || parts.some(part => !/^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$/.test(part))) return '请检查邮箱域名'
  return ''
}

// 姓名支持中文、带重音的文字、间隔号、连字符及外文撇号。人员显示名额外允许数字和下划线。
export function nameError(value: string, display = false) {
  const name = value.trim()
  if (!name) return '请输入姓名'
  if (lengthOf(name) > 64) return '姓名最多 64 个字符'
  const format = display ? /^[\p{L}\p{N}][\p{L}\p{M}\p{N}]*(?:[ ·•・.'’_-][\p{L}\p{N}][\p{L}\p{M}\p{N}]*)*$/u
    : /^\p{L}[\p{L}\p{M}]*(?:[ ·•・.'’-]\p{L}[\p{L}\p{M}]*)*$/u
  if (!hiddenCharacter.test(value) && format.test(name)) return ''
  return display ? '请检查姓名中的符号' : '请检查姓名中的数字或符号'
}

// 新建账号和登录都要能识别同一串文字，纯数字的 11 位标识留给手机号。
export function usernameError(value: string) {
  const id = value.trim()
  if (!id) return '请输入登录账号'
  if (lengthOf(id) > 64) return '登录账号最多 64 个字符'
  if (hiddenCharacter.test(value) || !/^[\p{L}\d_.-]+$/u.test(id) || !/[\p{L}\d]/u.test(id)) return '账号仅支持文字、数字、点、下划线和短横线'
  if (/^[\d-]+$/.test(id) && (id.length === 11 || id.includes('-')) && !phonePattern.test(id)) return '请输入有效的 11 位手机号'
  return ''
}

export function accountError(value: string) {
  if (!value.trim()) return '请输入手机号、工作邮箱或账号'
  if (hiddenCharacter.test(value)) return '请移除账号中的不可见字符'
  if (value.includes('@')) return emailError(value)
  if (/^[\d -]+$/.test(value.trim()) && /[ -]/.test(value.trim())) return mobileError(value)
  return usernameError(value)
}

// 只接受设备标识或官方地址。测试已绑定设备时可留空，关闭推送无需填写新标识。
export function barkKeyError(value: string) {
  if (!value.trim()) return '请填写 Bark Key'
  if (hiddenCharacter.test(value) || !/^(?:(?:https:\/\/)?api\.day\.app\/)?[a-zA-Z0-9_-]{8,128}\/?$/.test(value.trim())) return '请填写有效的设备标识或官方推送地址'
  return ''
}

// 旧密码确认沿用原长度，检查空白和控制字符时不改写用户输入。
export function passwordCharacterError(value: string) {
  return hiddenCharacter.test(value) || /\s/u.test(value) ? '密码不能包含空白或控制字符' : ''
}

export function passwordError(value: string) {
  const count = lengthOf(value)
  if (!count) return '请输入密码'
  const invalidCharacter = passwordCharacterError(value)
  if (invalidCharacter) return invalidCharacter
  if (count < 8) return '还需输入 ' + (8 - count) + ' 个字符'
  if (count > 16) return '最多 16 个字符，请减少 ' + (count - 16) + ' 个'
  return ''
}

// 强度只提供本地建议，不改变提交条件。长密码中若不断重复同一小段，也要提醒用户。
export function passwordStrength(value: string) {
  const count = lengthOf(value)
  const result = (score: number, message: string) => ({
    score, label: ['等待输入', '较弱', '一般', '较强', '很强'][score], percent: score * 25, message,
  })
  if (!count) return result(0, '选一组你好记、别人难猜的密码。')
  if (passwordError(value)) {
    if (count < 8 && !passwordCharacterError(value)) return result(1, '继续输入，可以试试加入数字或符号。')
    return result(1, '按上方提示调整后，再看看强度变化。')
  }
  if (new Set(value).size < 5 || /^(.+)\1+$/u.test(value) || /(.)\1{3}/u.test(value)) {
    return result(1, '重复的内容有点多，换几位试试。')
  }
  const types = [/\p{Ll}/u, /\p{Lu}/u, /\p{N}/u, /[^\p{L}\p{N}\s]/u, /\p{Lo}/u].filter(r => r.test(value)).length
  const score = Math.max(1, Math.min(4, types + Number(count >= 12) - Number(count < 12 && types > 2)))
  if (/(?:0123|1234|2345|3456|4567|5678|6789|9876|8765|7654|6543|5432|4321|3210|abcd|dcba|qwer|asdf)/i.test(value)) {
    return result(Math.min(2, score), '避开连续数字或字母，会更难猜。')
  }
  if (score === 1) return result(1, '长度够了，再混合几种字符试试。')
  if (score === 2) return result(2, '再加些不同的字符，组合会更丰富。')
  if (score === 3) return result(3, '组合不错，记得为每个账号单独设置。')
  return result(4, '这组密码很强，建议用密码管理器保存。')
}
