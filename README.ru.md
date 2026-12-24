# TENSOR

[English](README.md) | **Русский**

Лаунчер и движок для запуска вашей копии игры на Windows, с упором на слабые видеокарты: GTX 1650 с 4 ГБ и похожие.

- Свой апскейлер и свой генератор кадров (от 2x до 6x). Работают на любой видеокарте.
- F10 в игре открывает все настройки, те же, что в лаунчере. F9 показывает счётчик кадров.
- Лаунчер сам проверяет и ставит новые версии.

**Файлов игры здесь нет.** Нужна своя копия. Проект не связан с Rockstar Games, Take-Two, Microsoft и Sony.

## Установка

Скачайте `TENSOR-<версия>.zip` из раздела [Releases](../../releases/latest), распакуйте целиком и запустите
`TENSOR Launcher.exe`. Подробнее в [README_RU.txt](README_RU.txt).

## Сборка

Нужны Windows, Visual Studio с C++ и Windows SDK, Rust и Node.js 24.

```powershell
cd launcher
npm ci
npx vite build
cd src-tauri
cargo +stable build --release
cd ..\..
$env:RUSTFLAGS = '-C target-cpu=x86-64-v3'
cargo build --release -p larp --target x86_64-pc-windows-msvc
```
