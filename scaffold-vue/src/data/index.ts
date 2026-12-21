/* ============================================================
   品牌与全局配置：换品牌只改这里。
   ============================================================ */
// 这里的名称同时用于浏览器初始标题、路由标题、登录页和版权。只放公开文字，不要填入密钥。
const name = '通用后台管理系统'
export const APP = Object.freeze({
  name,
  shortName: '管理后台',
  subtitle: 'Admin Console',
  version: 'v1.0.0',
  copyright: `© ${new Date().getFullYear()} ${name}`,
  // 登录展示区开始。标题每个元素占一行，沿用同一组入场动效。图标名来自现有图标库。
  login: {
    label: '通用后台底座',
    headline: ['统一的后台底座，', '专注业务本身。'],
    lead: '用户、角色、菜单、部门、字典与审计开箱即用，新业务模块只需关注字段与流程。',
    capabilities: [
      { icon: 'role', title: '角色与按钮权限', desc: '菜单、按钮两级授权，前后端同一套权限码' },
      { icon: 'layers', title: '数据权限', desc: '全部 / 本部门及下级 / 本部门 / 本人' },
      { icon: 'log', title: '操作审计', desc: '登录日志与操作日志自动记录' },
      { icon: 'code', title: '代码生成', desc: '导入数据表，生成业务模块开发骨架' },
    ],
  },
  // 登录展示区结束。
})

/* ── 导航 ─────────────────────────────────────────────────── */
export interface NavLeaf {
  key: string
  label: string
  icon: string
  path: string
}

export interface NavGroup {
  key: string
  label: string
  icon: string
  /** 顶层单页菜单（如工作台）没有分组标题 */
  single?: boolean
  items: NavLeaf[]
}

/* ── 业务行类型（与后端返回字段对应） ─────────────────────── */
export interface BaseRow {
  id: number
  status: number
  createTime?: string
  [key: string]: any
}

export interface Menu extends BaseRow {
  name: string
  parentId: number
  type: 'dir' | 'menu' | 'btn'
  icon?: string
  path?: string
  component?: string
  permission?: string
  visible?: number
  sort?: number
  children?: Menu[]
}

export interface Dept extends BaseRow {
  name: string
  parentId: number
  leader?: string
  phone?: string
  email?: string
  sort?: number
  memberCount?: number
  children?: Dept[]
}

/** 头像底色：由名称稳定映射，避免同一个人每次颜色不同 */
export const AVATAR_TINTS = ['#236de9', '#3f9d3a', '#4b5a63', '#2f8f9d', '#7a5cd6', '#c2603e']
