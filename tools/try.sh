#!/bin/zsh
# 测试用的独立一份：自己的设置、编的数据，不读你的真实内容
# tools/try.sh start [zh|en]     启动
# tools/try.sh "命令 参数" …      发命令，见 Sources/Debug.swift
# tools/try.sh stop              停止并清掉测试设置
R="${0:A:h:h}"; STATE="${TMPDIR:-/tmp}/brim-try.state"     # 记着：文件夹、程序进程号、管道进程号
[[ -f $STATE ]] && read -r DIR APP HOLD < "$STATE"
running() { [[ -n $APP ]] && [[ "$(ps -o command= -p $APP 2>/dev/null)" == *dist/Brim.app* ]] }
stop() { running && kill $APP $HOLD 2>/dev/null; : > "$STATE"; defaults delete local.xiaodao.test 2>/dev/null; true }
case "$1" in
  start)
    stop; sleep 0.5; DIR=$(mktemp -d); mkfifo "$DIR/in"
    defaults write local.xiaodao.test language "${2:-en}"
    sleep 86400 > "$DIR/in" &! HOLD=$!
    XIAODAO_DEMO=1 XIAODAO_TEST_HOME="$DIR/home" nohup "$R/dist/Brim.app/Contents/MacOS/Xiaodao" < "$DIR/in" > "$DIR/log" 2>&1 &! APP=$!
    echo "$DIR $APP $HOLD" > "$STATE"; sleep 1.5; running && echo started || { cat "$DIR/log"; exit 1; } ;;
  stop) stop; echo stopped ;;
  "") sed -n '2,5p' "$0" ;;
  *)
    running || { echo "not running. Start it with: tools/try.sh start"; exit 1; }
    N=$(wc -l < "$DIR/log"); for c in "$@"; do print -r -- "$c" > "$DIR/in"; sleep 0.6; done; tail -n +$((N+1)) "$DIR/log" ;;
esac
