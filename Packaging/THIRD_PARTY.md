# Сторонние компоненты

«Поток» использует самостоятельные исполняемые файлы и библиотеки сторонних проектов. Их лицензии и уведомления сохранены в приложении. Чтобы их увидеть, откройте в Finder контекстное меню «Потока», выберите «Показать содержимое пакета» и перейдите в `Contents/Resources/runtime`.

- [Sparkle 2.11.1](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.1) отвечает за обновления. Библиотека находится в `Contents/Frameworks`, лицензии — в `Contents/Resources/Sparkle-LICENSE.txt` и в комплекте поставки.
- [CPython 3.12.16](https://www.python.org/) из [python-build-standalone](https://github.com/astral-sh/python-build-standalone/releases/tag/20261215). Лицензия Python в `lib/python3.12/LICENSE.txt`.
- [yt-dlp](https://github.com/yt-dlp/yt-dlp) и [yt-dlp-ejs](https://github.com/yt-dlp/ejs). Лицензии в `lib/python3.12/site-packages/yt_dlp*.dist-info/licenses`. Уведомления для astring и meriyah включены в `yt_dlp_ejs/yt/solver/lib.min.js`.
- [Deno](https://github.com/denoland/deno) поставляется как отдельная программа. Текст лицензии находится в `lib/python3.12/site-packages/deno-*.dist-info/licenses`.
- [ONNX Runtime](https://github.com/microsoft/onnxruntime) от Microsoft и [NumPy](https://numpy.org/). В `lib/python3.12/site-packages` см. `onnxruntime/LICENSE`, `onnxruntime/ThirdPartyNotices.txt` и `numpy-*.dist-info/LICENSE.txt`.
- Все версии Python-пакетов и SHA-256 исходных колёс указаны в `requirements.lock`. Остальные уведомления помещены в соответствующие папки `*.dist-info` в `lib/python3.12/site-packages`.

## FFmpeg

This software uses libraries from the [FFmpeg project](https://ffmpeg.org/) under the [GNU LGPL v2.1 or later](https://ffmpeg.org/legal.html). FFmpeg is a separate executable linked to shared FFmpeg libraries. The corresponding unmodified source is included in `ffmpeg-9.1.tar.xz` alongside the build script `build-ffmpeg.sh` and the LGPL license text. The archive is also available [directly from FFmpeg](https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz).

Для сборки создайте папки `Packaging` и `.build/vendor` внутри одного каталога. Поместите скрипт в первую папку, исходный архив во вторую. На Mac с Apple Silicon и Command Line Tools запустите `bash Packaging/build-ffmpeg.sh` из общего каталога. Результат появится в `.build/vendor/ffmpeg-9.1/stage/usr/local`. Приложение использует ffmpeg, ffprobe и динамические библиотеки с основным номером версии из `runtime/bin`. Изменение содержимого пакета требует новой подписи.

## Разделение звука

Используется модель UVR-MDX-NET-Inst_HQ_3 проекта [Ultimate Vocal Remover](https://github.com/Anjok07/ultimatevocalremovergui#license). Благодарим разработчиков UVR и авторов моделей MDX-Net. Код обработки в «Потоке» запускает локальный ONNX Runtime. Само приложение UVR и веса модели в дистрибутив не входят. При необходимости «Поток» получает файл из [публичного репозитория моделей UVR](https://github.com/TRvlvr/model_repo/releases/tag/all_public_uvr_models). Условия использования моделей опубликованы авторами UVR.
