#!/bin/bash

# Meta Screen 诊断脚本
# 用于检查和清理可能导致卡死的问题

echo "🔍 Meta Screen 诊断工具"
echo "========================"
echo ""

# 检查历史文件夹
HISTORY_PATH="$HOME/Library/Application Support/Meta Screen/History"

if [ -d "$HISTORY_PATH" ]; then
    echo "📁 历史文件夹存在"
    
    # 统计文件数量
    FILE_COUNT=$(find "$HISTORY_PATH" -type f | wc -l)
    echo "   文件数量: $FILE_COUNT"
    
    # 计算总大小
    TOTAL_SIZE=$(du -sh "$HISTORY_PATH" | cut -f1)
    echo "   总大小: $TOTAL_SIZE"
    
    # 检查是否有超大文件
    echo ""
    echo "🔎 检查超大文件 (>10MB):"
    find "$HISTORY_PATH" -type f -size +10M -exec ls -lh {} \; | awk '{print "   " $9 " - " $5}'
    
    # 检查是否有过多文件
    if [ $FILE_COUNT -gt 30 ]; then
        echo ""
        echo "⚠️  警告: 历史文件过多 ($FILE_COUNT 个)"
        echo "   建议清理旧文件"
        read -p "是否清理历史记录? (y/n) " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            rm -rf "$HISTORY_PATH"/*
            echo "✅ 已清理历史记录"
        fi
    else
        echo "✅ 文件数量正常"
    fi
else
    echo "📁 历史文件夹不存在（这是正常的如果第一次运行）"
fi

echo ""
echo "🧹 清理建议："
echo "   1. 如果遇到卡死，删除历史文件夹:"
echo "      rm -rf \"$HISTORY_PATH\""
echo ""
echo "   2. 如果程序无响应，强制退出:"
echo "      killall 'Meta Screen'"
echo ""
echo "   3. 重置所有设置:"
echo "      defaults delete com.yourcompany.Meta-Screen"
echo ""

# 检查进程
echo "🔍 检查运行状态:"
if pgrep -x "Meta Screen" > /dev/null; then
    echo "   ✅ 程序正在运行"
    
    # 获取进程信息
    PID=$(pgrep -x "Meta Screen")
    echo "   PID: $PID"
    
    # 检查CPU使用率
    CPU=$(ps -p $PID -o %cpu | tail -1)
    echo "   CPU: $CPU%"
    
    # 检查内存使用
    MEM=$(ps -p $PID -o rss | tail -1)
    MEM_MB=$((MEM / 1024))
    echo "   内存: ${MEM_MB}MB"
    
    if [ $MEM_MB -gt 500 ]; then
        echo "   ⚠️  内存使用偏高"
    fi
    
    if (( $(echo "$CPU > 50" | bc -l) )); then
        echo "   ⚠️  CPU使用率高，可能卡住了"
    fi
else
    echo "   ❌ 程序未运行"
fi

echo ""
echo "📊 系统信息:"
echo "   macOS 版本: $(sw_vers -productVersion)"
echo "   内存: $(sysctl hw.memsize | awk '{print $2/1024/1024/1024 "GB"}')"

echo ""
echo "✅ 诊断完成"
echo ""
echo "如果问题持续，请查看 Console.app 中的日志："
echo "   过滤: 'Meta Screen' 或 'com.metascreen'"
