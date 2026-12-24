# Brim

[English](README.md) | 简体中文

Brim 把 MacBook 的刘海变成一个小面板，放音乐、日程、文件和常用小工具。鼠标移到刘海上点一下就展开，移开后又只是一块刘海。

![展开、暂停播放、把电量放到刘海旁](docs/open-zh.gif)

用原生 Swift 写成，没有第三方依赖，闲置时几乎不占 CPU。界面有简体中文和英文。

[能做什么](#能做什么) · [安装](#安装) · [分类细看](#分类细看) · [让 AI 帮你改](#让-ai-帮你改) · [隐私](#权限和隐私)

## 能做什么

![主页各个区域的说明](docs/overview-zh.png)

- **控制音乐和视频**：播放、暂停，在刘海上滑一下就切歌。
- **看今天的日程**：来自滴答清单和苹果日历，也可以新增。
- **把文件拖到刘海**：隔空投送，或者先暂存。也可以新建 Word、Excel、PPT 和文本文件。
- **打开常用软件**，复制常用文本。
- **几个小工具**：便签、镜子、提词器、暂时不黑屏。
- **问 Claude 或 ChatGPT**，或者生成邮件简报。这部分可选，默认关闭。

不需要全部都用，每个功能在设置里都有单独的开关。

把文件拖到刘海，放在左边是隔空投送，放在右边是存进托盘：

![把文件拖到刘海](docs/tray-zh.gif)

点右上角的图标，打开便签、镜子和提词器。这里的镜子用插图代替了真实的摄像头画面。

![依次打开便签、镜子和提词器](docs/tools-zh.gif)

## 安装

需要 Apple 芯片的 Mac、macOS 14 或更新版本。没有刘海的 Mac 和外接屏也能用，会在屏幕顶部画一个同样的形状。

1. 打开「终端」，装苹果的命令行工具（装过的跳过）：

   ```bash
   xcode-select --install
   ```

2. 下载并安装：

   ```bash
   git clone https://github.com/shadowofdeepdark/Brim.git
   cd Brim
   ./build.sh install
   ```

它会在你的电脑上编译，放进「应用程序」并打开。这里不提供编译好的安装包：Brim 没有苹果的付费开发者签名，从网页下载的成品会被 macOS 拦下。

更新时在同一个文件夹里运行 `git pull && ./build.sh install`，设置和数据都会保留。

## 基本操作

| 想做什么 | 怎么操作 |
|---|---|
| 展开 | 鼠标移到刘海上，点一下或双指下拉 |
| 收起 | 移开鼠标、上滑，或按 Esc |
| 换页 | 点左上角的图标，或双指左右横扫 |
| 切歌 | 收起时在刘海上双指左滑下一首，右滑上一首 |
| 打开设置 | 右上角的齿轮，或右键刘海 |

知道这些就可以用了，下面是每一部分的详细说明。

## 分类细看

这里逐个说明每个按钮，点标题展开。

<details>
<summary><b>顶部这一排图标分别是什么</b></summary>

左边是各个页面：

![顶部左侧图标说明](docs/bar-left-zh.png)

右边是电量和小工具：

![顶部右侧图标说明](docs/bar-right-zh.png)

换页的样子：

![在托盘、AI、简报之间切换](docs/pages-zh.gif)

</details>

<details>
<summary><b>收起的时候</b></summary>

刘海两旁可以显示正在播放、电量、日期和时间。日程快开始时，这里会出现倒计时。

![收起时刘海两旁的显示](docs/collapsed-zh.png)

</details>

<details>
<summary><b>播放器</b></summary>

![播放器按钮说明](docs/player-zh.png)

同时开着两个播放器时，会多出一个小图标，点一下切换。

</details>

<details>
<summary><b>调整栏目的宽度和位置</b></summary>

鼠标移到主页的某一栏，右上角会出现两个小按钮，每一栏都一样。

![调整宽度、单独看一栏、缩小一栏](docs/columns-zh.gif)

</details>

<details>
<summary><b>日历和常用软件</b></summary>

![日历和常用软件的按钮说明](docs/calendar-zh.png)

</details>

<details>
<summary><b>文件：隔空投送、托盘、新建文件</b></summary>

在托盘里可以做的事：

![托盘说明](docs/tray-zh.png)

新建文件：

![新建文件的菜单说明](docs/new-file-zh.png)

</details>

<details>
<summary><b>便签、镜子、提词器</b></summary>

便签和镜子会在主页多出一栏：

![便签和镜子说明](docs/notes-mirror-zh.png)

提词器让讲稿在摄像头下方滚动，看稿时视线也在镜头附近。用的时候 Brim 不会自动收起。

![提词器按钮说明](docs/teleprompter-zh.png)

</details>

<details>
<summary><b>常用文本</b></summary>

![常用文本说明](docs/snippets-zh.png)

</details>

<details>
<summary><b>AI 和邮件简报（默认关闭）</b></summary>

在 设置 › 功能 里打开。要先装好 [Claude Code](https://claude.com/claude-code) 或 ChatGPT 并登录，用的是你自己的账号和额度。

![提问页面说明](docs/ai-zh.png)

简报会读「邮件」软件的收件箱，列出要处理和要回复的事：

![邮件简报说明](docs/briefing-zh.png)

Claude Code 等你批准操作时，刘海也可以提醒。

</details>

<details>
<summary><b>设置：打开和关闭功能</b></summary>

![设置里的功能开关](docs/settings-zh.png)

关掉一个功能后，存过的内容会留着。

**文渡新文献** 显示文渡（Waypost）里订阅的期刊新文章。文渡是我写的另一个文献软件，没有的话不用开。

语言、在哪个屏幕上显示、背景样式（纯黑、深色玻璃、深色玻璃渐变、透明玻璃）也在设置里改。

</details>

## 让 AI 帮你改

你下载的是全部源代码，想改成什么样都可以。在 Brim 文件夹里打开 Claude Code、Codex 或 Cursor，直接说，比如：

> 把日历放到最左边，默认显示月视图，然后重新安装。

> 加一个番茄钟，做成主页的一栏。

文件夹里的 [AGENTS.md](AGENTS.md) 写明了代码结构、怎么编译和怎么测试，供 AI 参考。改动只影响你自己电脑上的这一份。

## 关于这个项目

我不是专业的开发者。Brim 是做给自己用的，觉得也许别人用得上，就把代码公开了。

我主要只修自己遇到的问题，不会经常维护，也不一定能回复每个反馈或添加新功能。有兴趣的话欢迎接着做：fork 一份自己改，或者发 Pull Request。

## 权限和隐私

Brim 没有服务器，不收集任何数据。macOS 会在你第一次用到某项功能时询问权限，不给也不影响其他功能：

| 权限 | 用在哪里 |
|---|---|
| 自动化：滴答清单、访达、邮件 | 读日程和新增任务；在当前文件夹新建文件；生成简报 |
| 日历 | 显示和新增苹果日历的日程 |
| 摄像头 | 镜子，打开时才用 |
| 辅助功能 | 把问题自动粘贴到其他 AI 软件（默认关闭） |

用到 AI 时，内容会发给对应的公司：

- 提问时，发出你的问题；问到日程时，还会带上最近的日程。
- 生成简报时，发出最近几天邮件的发件人、标题和正文开头，由 Claude 处理。Brim 只读邮件，不会回复、删除或标为已读，处理时 Claude 不能联网，也不能动文件。

对话记录、便签和简报都只存在你的电脑上，没有加密，位置是 `~/Library/Application Support/Xiaodao/`。

## 已知限制

- 目前只在一台带刘海的 MacBook（macOS 27）上测试过。
- 播放器用的是苹果没有公开的接口，macOS 大版本更新后可能失效，要等修改。
- Brim 用本地签名。如果你电脑上有恶意程序冒用同一个标识，可能用到你给 Brim 的权限。
- 日历按中国版的滴答清单测试，国际版 TickTick 没有试过。

## 卸载

先在 设置 › 通用 里关掉「登录时启动」；开过 Claude Code 批准提醒的，也在 设置 › AI 里关掉。然后退出 Brim，把「应用程序」里的 Brim 移到废纸篓。

想连数据一起删，再把 `~/Library/Application Support/Xiaodao/` 文件夹移到废纸篓。托盘里新建的文件也在这个文件夹里，删之前看一眼。

## 许可

[MIT](LICENSE)。可以自由使用、修改和分享。
