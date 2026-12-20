import { test } from 'node:test'
import assert from 'node:assert/strict'
import { passwordError, passwordStrength, accountOf, accountError, barkKeyError, emailError, mobileError, nameError, usernameError } from '../credentials.ts'

// 登录标识的分隔符只用于手机，不能误改邮箱和旧账号。
test('手机号、邮箱和旧用户名可辨认，非法内容就地提示', () => {
  assert.equal(accountOf(' 138 0013-8000 '), '13800138000')
  for (const user of ['138-0013-8000', 'a-b+1@example.com', '旧账号_1']) assert.equal(accountError(user), '')
  for (const user of ['', 'name@', 'a..b@work.test', '12800138000', 'a b', 'a<1']) assert.ok(accountError(user))
})

test('密码支持 8 到 16 个完整字符，粘贴超长内容会报错', () => {
  assert.match(passwordError('1234567'), /还需输入 1/)
  assert.equal(passwordError('12345678'), '')
  assert.equal(passwordError('a'.repeat(15) + '😊'), '')
  assert.ok(passwordError('a'.repeat(17)))
  assert.ok(passwordError('abc 123456'))
})

test('强度有等待状态和四档分值，最高档可达百分之百', () => {
  assert.deepEqual(['', '12345678', 'abcd1234', 'Aa1!eF9?', 'Coffee!River7'].map(p => passwordStrength(p).percent), [0, 25, 50, 75, 100])
  assert.equal(passwordStrength('aB1!'.repeat(4)).score, 1)
  assert.equal(passwordStrength('TooLongForOurLimit123!').score, 1)
})

// 输入时要告诉用户为什么需要调整。强度建议不能回显用户输入的密码。
test('强度文案能区分重复、顺序、长度和格式问题', () => {
  assert.match(passwordStrength('').message, /好记/)
  assert.match(passwordStrength('Aa1').message, /继续/)
  assert.match(passwordStrength('12345678').message, /连续/)
  assert.match(passwordStrength('Ab5!xyAb5!xy').message, /重复/)
  assert.match(passwordStrength('invalid password').message, /调整/)
  assert.match(passwordStrength('Coffee!River7').message, /密码管理器/)
  for (const input of ['Aa1!eF9?', 'Coffee!River7', 'abc#.!18']) {
    assert.ok(!passwordStrength(input).message.includes(input))
  }
  assert.ok(passwordError('1234\u200B5678'))
  assert.equal(passwordError('a<>/#1!😊'), '')
})

test('初始化使用姓名，人员显示名可带编号，校验不误伤中外文', () => {
  for (const name of ['张明', '阿依·古丽', '王 小明', 'O’Neil', 'José María', 'Anne-Marie', 'E\u0301ric']) assert.equal(nameError(name), '')
  for (const name of ['李@明', '1234', '张\u200B明', '张\n明', '★', '名'.repeat(65)]) assert.ok(nameError(name))
  assert.equal(nameError('客服_01', true), '')
  assert.ok(nameError('客服_01'))
  assert.equal(nameError('𠀀'.repeat(64)), '')
})

test('工作邮箱、手机分组和登录名区分校验，不吞掉非法分隔符', () => {
  for (const value of ['138 0013 8000', '13800138000', '138-0013-8000']) assert.equal(mobileError(value), '')
  for (const value of ['138--00138000', '-13800138000', '13800138000\u200B', '138A0138000']) assert.ok(mobileError(value))
  for (const value of ['a@-bad.org', 'a@example-.com', 'a..b@example.org', 'a@b..org', 'a@b.org\n', '中文@a.org']) assert.ok(emailError(value))
  assert.equal(emailError('test.ops+1@a-b.example'), '')
  assert.equal(usernameError('售后-02'), '')
  for (const id of ['@admin', '___', 'a\u200Bb', 'a'.repeat(65)]) assert.ok(usernameError(id))
})

test('设备字段既能粘贴官方完整地址，也能直接填设备标识', () => {
  for (const value of ['sampleKey_1', 'https://api.day.app/test-key1/', 'api.day.app/sampleKey']) assert.equal(barkKeyError(value), '')
  for (const value of ['test', 'http://api.day.app/test-key1', 'https://example.com/sampleKey', '设备编号', 'a'.repeat(129), 'sampleKey?x']) assert.ok(barkKeyError(value))
})
