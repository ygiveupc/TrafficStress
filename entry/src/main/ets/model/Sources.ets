/**
 * 压测源 / 测速源预置清单（压测页与测速页共用，避免两处地址漂移）
 *
 * 选源原则：
 *  1. 优先国内 CDN 的「大文件」直链：文件越大越能撑住长时间压测，速度也越接近线路上限。
 *  2. 不依赖 Referer / Cookie：App 端只带常规浏览器 UA，凡是需要防盗链校验的源都不收录。
 *  3. 多源混合时按请求轮换，单站被限流也能靠其余源维持吞吐。
 *
 * 每个地址都实测过：返回 206/200 且首个分片速度正常才收录。
 */

/** 通用源描述 */
export class SourceOption {
  name: string = '';
  url: string = '';
  note: string = '';
}

export function makeSource(name: string, url: string, note: string): SourceOption {
  const s: SourceOption = new SourceOption();
  s.name = name;
  s.url = url;
  s.note = note;
  return s;
}

/** Ubuntu 服务器版 ISO 路径（各镜像通用，跟随最新点版本） */
export const ISO_PATH: string = '/ubuntu-releases/26.04.1/ubuntu-26.04.1-live-server-amd64.iso';

/** 腾讯 CDN 上的微信安装包，约 270MB，全国节点覆盖最好 */
const WECHAT_EXE: string = 'https://dldir1.qq.com/weixin/Windows/WeChatSetup.exe';
/** 爱奇艺客户端安装包（mac dmg），约 39MB */
const IQIYI_DMG: string = 'https://static-d.iqiyi.com/ext/common/iQIYIMedia_000.dmg';
/** 天翼云桌面安装包，约 83MB */
const CTYUN_EXE: string = 'https://desk.ctyun.cn:8999/desktop-prod/software/windows_tob_client/15/64/202030001/' +
  'CtyunClouddeskUniversal_2.3.0_202030001_x86_20240327104015_Setup.exe';
/** 百度网盘客户端安装包（百度 PCDN 大文件） */
const BAIDUPAN_EXE: string = 'https://issuepcdn.baidupcs.com/issue/netdisk/yunguanjia/BaiduNetdisk_7.54.0.103.exe';
/** Cloudflare 官方测速下载接口（单次 16MB） */
const CF_DOWN: string = 'https://speed.cloudflare.com/__down?bytes=16777216';

/**
 * 压测源列表。
 * 约定：index 1 为「多源混合」（url 为空），最后一个为「自定义地址」（url 为空），
 * 页面逻辑依赖这两个位置，调整顺序时需同步 Index.ets 的 currentUrls()。
 */
export const STRESS_SOURCES: SourceOption[] = [
  makeSource('微信安装包（腾讯 CDN · 推荐）', WECHAT_EXE,
    '腾讯自建 CDN，全国节点最多、最稳；约 270MB，实测 6MB/s+'),
  makeSource('多源混合（自动轮换 · 防限流）', '',
    '在下面所有预置源之间轮换请求，单站被限流也能保持整体速度'),
  makeSource('华为云镜像（国内）', `https://mirrors.huaweicloud.com${ISO_PATH}`,
    '2.7GB ISO 文件，华为云 CDN，实测 5MB/s+'),
  makeSource('爱奇艺客户端（国内 CDN）', IQIYI_DMG,
    '约 39MB 安装包，爱奇艺 CDN，实测 9MB/s'),
  makeSource('天翼云桌面（电信 CDN）', CTYUN_EXE,
    '约 83MB 安装包，中国电信天翼云，实测 6MB/s'),
  makeSource('百度网盘客户端（国内 CDN）', BAIDUPAN_EXE,
    '百度 PCDN 大文件，实测 3MB/s+'),
  makeSource('网易镜像（国内）', `https://mirrors.163.com${ISO_PATH}`,
    '公共镜像站大文件，速度中等但长期可用'),
  makeSource('CERNET 镜像（教育网）', `https://mirrors.cernet.edu.cn${ISO_PATH}`,
    '教育网统一入口，自动就近调度；校园网/联通线路表现好'),
  makeSource('Cloudflare 测速节点', CF_DOWN,
    '官方测速接口，国内线路普遍偏慢，出国线路可用'),
  makeSource('自定义地址（仅限自有/授权服务器）', '',
    '仅允许自有或已授权服务器')
];

/** 测速源列表（测速要的是「短时间能跑满」，选大文件 + 多连接友好） */
export const SPEED_SOURCES: SourceOption[] = [
  makeSource('微信安装包（腾讯 CDN · 推荐）', WECHAT_EXE,
    '腾讯 CDN 全国节点，测国内带宽最准'),
  makeSource('华为云镜像（国内）', `https://mirrors.huaweicloud.com${ISO_PATH}`,
    '2.7GB ISO，华为云 CDN，长连接稳定'),
  makeSource('爱奇艺客户端（国内 CDN）', IQIYI_DMG,
    '爱奇艺 CDN，实测单连接 9MB/s'),
  makeSource('天翼云桌面（电信 CDN）', CTYUN_EXE,
    '电信天翼云，电信线路更优'),
  makeSource('网易镜像（国内）', `https://mirrors.163.com${ISO_PATH}`,
    '公共镜像站大文件，速度中等'),
  makeSource('CERNET 镜像（教育网）', `https://mirrors.cernet.edu.cn${ISO_PATH}`,
    '教育网统一入口，校园网内很快'),
  makeSource('Cloudflare 测速节点', 'https://speed.cloudflare.com/__down?bytes=52428800',
    '官方测速接口，国内线路可能偏慢'),
  makeSource('自定义地址', '',
    '仅限自有或已授权的服务器')
];
