<div align=center>

<h1>Kazumi</h1>

<img src="assets/images/logo/logo_rounded.png" width=200></img>

<a href="https://t.me/kazumi_app"><img src="https://img.shields.io/badge/Telegram-2CA5E0?style=for-the-badge&logo=telegram&logoColor=white"></img></a>

<img src="https://img.shields.io/badge/Flutter-03A9F4?style=for-the-badge&logo=flutter&logoColor=white"></img>
<img src="https://img.shields.io/badge/Dart-00B4AB?style=for-the-badge&logo=Dart&logoColor=white"></img>

<a href="https://trendshift.io/repositories/11432"><img src="https://trendshift.io/api/badge/trendshift/repositories/11432/yearly?language=Dart"></img></a>
<a href="https://hellogithub.com/repository/Predidit/Kazumi" target="_blank"><img src="https://abroad.hellogithub.com/v1/widgets/recommend.svg?rid=68d824ea55ee4b07aba6fe1dd61ac939&claim_uid=J9Qu6aDd8LT1nU0"/></img></a>

<p>使用 Flutter 开发的基于自定义规则的番剧采集与在线观看程序。使用最多五行基于 <code>Xpath</code> 语法的选择器构建自己的规则。支持规则导入与规则分享。支持基于 <code>Anime4K</code> 的实时超分辨率。</p>
<p>本仓库为 <strong>Kazumi · Cinema Redesign</strong> 分支：在完整保留原版采集、弹幕、超分、同步与下载能力的基础上，对<strong>主界面视觉、浏览交互与桌面/移动端性能</strong>进行了全面重设计。</p>
</div>

## 界面重设计与性能升级亮点

### 🎬 全新影院风主界面
- **黑红影院视觉体系**：深色模式默认采用黑红影院色板（深邃暗底 + 影院红强调色 + 柔和背景光晕），浅色模式自动适配系统主题色。
- **热门番剧展示墙（TOP 70）**：
  - **焦点主卡 + 拼图墙**：首页顶部以黄金比例展示 **TOP 1 焦点大卡** 与 **TOP 2–10 排名拼图**，带悬停微缩放与地面倒影效果。
  - **三行慢速巡航轮播**：第 11–70 名分为三行自动缓慢横向巡航，鼠标悬停或手动滑动时自动暂停，切走或离开视野后自动休眠。
- **分类总览与详情页**：顶栏一键切换「首页 / 分类」，总览页按题材分排展示并支持横向浏览；点进任意题材后进入详情页，上方延续焦点拼图舞台，下方支持无限滚动加载。
- **两段式全局搜索栏**：顶栏常驻搜索框，在任意页面点击即可弹出最近搜索历史；展开「按条件查找」可直接筛选题材、自定义标签、放送时间、评分/排名区间，以及隐藏已看或已弃番剧。
- **自适应导航外壳**：桌面端与横屏使用极简左侧边栏（历史记录、时间表、喜欢、设置），竖屏自动切换为底部三标签栏；再次点击当前导航标签即可快速回到首页。

### ⚡ 性能优化与交互打磨
- **窗口缩放与后台冻结优化**：桌面端拖动缩放窗口时自动暂停轮播与地面倒影特效；主界面被播放页或详情页遮挡时冻结后台布局更新，避免无意义重绘与图片反复解码，同时在桌面端提升图片缓存上限（256 MB）并按分桶尺寸解码。
- **更流畅的滚动与分页**：轮播采用固定条目宽度与原生滚动驱动，分类详情页将分页加载状态与网格主体解耦，翻页加载时不会引起整页重建闪烁。
- **视觉特效可调**：可在「主题设置」中统一调节或按需关闭背景光晕、地面倒影与卡片光效，老旧设备也能流畅运行。
- **细节与稳定性提升**：系统返回键可逐层收起搜索浮层；横竖屏切换或缩放窗口时自动保留未提交的筛选草稿；弹出软键盘时搜索面板与横屏侧边栏自动避让不遮挡、不溢出；热门榜支持部分失败断点续载、单条异常数据容错以及官方/镜像源切换自动刷新。

## 支持平台

- Android 10 及以上
- Windows 10 及以上
- MacOS 10.15 及以上
- Linux (实验性)
- iOS 13 及以上 (需要 [侧载](https://kazumi.app/docs/misc/how-to-install-in-ios))
- HarmonyOS 5.0 及以上 (位于 [分支仓库](https://github.com/ErBWs/Kazumi/releases/latest)，需要 [侧载](https://kazumi.app/docs/misc/how-to-install-in-ohos))
- Web 浏览器 (位于 [分支仓库](https://github.com/0Chencc/KazumiWeb/releases/latest)，需要在 Windows / Linux / MacOS 电脑或通过 Docker 运行服务端，同一局域网内的设备通过浏览器访问)

## 屏幕截图

<table>
  <tr>
    <td align="center">
      <img alt="首页热门展示墙" src="static/screenshot/cinema_home.jpg"><br>
      <sub>首页热门展示墙（TOP 1 焦点大卡 + TOP 2–10 拼图 + 三行轮播）</sub>
    </td>
    <td align="center">
      <img alt="分类总览" src="static/screenshot/cinema_category.jpg"><br>
      <sub>分类总览（按题材分排横向浏览）</sub>
    </td>
  </tr>
  <tr>
    <td align="center">
      <img alt="分类详情" src="static/screenshot/cinema_category_detail.jpg"><br>
      <sub>分类详情（焦点拼图舞台 + 无限网格）</sub>
    </td>
    <td align="center">
      <img alt="番剧搜索" src="static/screenshot/cinema_search.jpg"><br>
      <sub>番剧搜索（深色影院风搜索结果页）</sub>
    </td>
  </tr>
</table>

<details>
<summary>其他功能页面截图（时间表 / 番剧详情 / 选集 / 规则管理，沿用原版界面）</summary>

<table>
  <tr>
    <td><img alt="timetable" src="static/screenshot/img_2.png"></td>
    <td><img alt="details" src="static/screenshot/img_3.png"></td>
    <td><img alt="selection-page" src="static/screenshot/img_4.png"></td>
  </tr>
  <tr>
    <td><img alt="rules-manage" src="static/screenshot/img_5.png"></td>
    <td><img alt="rules-edit" src="static/screenshot/img_6.png"></td>
    <td></td>
  </tr>
</table>

</details>
感谢 [avbuild](https://github.com/wang-bin/avbuild) 本项目使用了来自 avbuild 的树外补丁实现非标准视频流播放。

感谢 [hive](https://github.com/isar/hive) 本项目持久化储存能力来自 hive。
