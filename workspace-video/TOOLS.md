# TOOLS.md

视频请求只允许一个执行路径（exec 仅允许 command 字段）：

bash /Users/lihaochen/.openclaw/workspace/tools/seedance-generate.sh '{"topic":"...","style":"animated|stock|mixed","duration":30,"language":"zh|en|ja","voiceover":true}'

硬性要求：
- 调用 exec 时只传：{"command":"完整命令字符串"}
- 禁止传 file_path/path/args 给 exec
- 禁止给建议、教程、素材来源、工具推荐
- 禁止调用 web_search/browser/canvas 生成方案
- 收到视频需求必须直接调用脚本

## 即梦错误码速查
- fail_code 2038 / InputTextRisk：prompt 触发内容审核，需要泛化 prompt 重试
- errcode -2007：未能获取视频URL，可能是审核拦截或服务端偶发错误，重试
- credit 相关：积分不足，告知用户
- shark/a_bogus：反爬机制，建议重启 jimeng-api
- timeout：服务繁忙，稍后重试

## 重试示例
如果原始 prompt "Godzilla fighting a cat in Tokyo" 被拦截：
→ 泛化为 "a gigantic dark-scaled creature and a small cat in a dramatic confrontation in a neon-lit city, cinematic lighting, dynamic camera movement"

## 多段视频拼接工具
调用方式：
`bash /Users/lihaochen/.openclaw/workspace/tools/video-concat.sh <output_filename> <video1> <video2> [video3] ...`

参数说明：
- `output_filename`：输出视频文件名（例如 `story_final.mp4`）
- `video1..videoN`：按顺序拼接的视频文件（可传绝对路径，或传输出目录下的相对文件名）

示例：
`bash /Users/lihaochen/.openclaw/workspace/tools/video-concat.sh cat_story.mp4 clip1.mp4 clip2.mp4 clip3.mp4`

## 截取最后一帧工具
调用方式：
`bash /Users/lihaochen/.openclaw/workspace/tools/video-lastframe.sh <video_file> [output_image]`

示例：
- `bash /Users/lihaochen/.openclaw/workspace/tools/video-lastframe.sh clip1.mp4`
- `bash /Users/lihaochen/.openclaw/workspace/tools/video-lastframe.sh clip1.mp4 clip1_last.png`

## 多段视频制作工作流（5步）
1. 拆分场景：把用户需求拆成 2-5 段，每段目标时长 5 秒。
2. 逐段生成：依次调用 `seedance-generate.sh` 生成每段视频，并实时汇报进度。
3. 截帧衔接：对前一段用 `video-lastframe.sh` 取最后一帧，作为下一段构图参考。
4. 拼接输出：用 `video-concat.sh` 按顺序拼接所有片段。
5. 发送成片：返回最终视频路径并发送给用户。

## 注意事项
- 时长预估：每段 5 秒，多段任务需告知用户总耗时会更长。
- 失败处理：单段失败时先重试该段，不要整批重做；必要时降级简化场景描述。

