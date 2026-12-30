## Главное в 1.8.7 против 1.8.6

- Если видеокарта не может запустить игру, движок и лаунчер теперь пишут причину. Раньше игра вылетала с кодом 0xC0000409 без объяснений. **Поддержки RX 580 и похожих карт это не добавляет:** RX 400, RX 500, Vega, RX 5000, GTX 10 и старше по-прежнему не работают, в них нет mesh-шейдеров.
- Когда на диске меньше 12 ГБ свободно, кеш распакованных текстур перестаёт расти, чтобы осталось место для файла подкачки. Уже сохранённое не удаляется. Пока места мало, новые районы могут грузиться дольше.
- В журнале видно, когда меняются тени от солнца: так проще искать, почему они мигают.
- В описании есть контакт: [@unknwnyoshi](https://t.me/unknwnyoshi).

### Не проверено

- Эта версия вышла без долгой проверки в игре: на одном ПК с GTX 1650 она загружалась и работала несколько минут. Прироста FPS не обещаем.
- Правки против дыма в помещениях, мигания теней и дрожания их краёв в коде есть, но выключены: в игре они ещё не проверены.

Если что-то сломалось, напишите нам и приложите `launcher.log`.

---

## What is new in 1.8.7, compared with 1.8.6

- When a graphics card cannot run the game, the engine and the launcher now say why. Before, the game crashed with code 0xC0000409 and no reason. **This does not add support for the RX 580 and cards like it:** RX 400, RX 500, Vega, RX 5000, GTX 10 and older still do not work, they have no mesh shaders.
- With less than 12 GB free on the drive, the store of unpacked textures stops growing and leaves room for the page file. Nothing already stored is deleted. While room is short, new places may take longer to load.
- The log tells when the sun's shadows change, which helps to find why they flicker.
- The read me has a contact: [@unknwnyoshi](https://t.me/unknwnyoshi).

### Not tested

- This version is out without a long test in the game: on one PC with a GTX 1650 it loaded and ran for a few minutes. We promise no gain in FPS.
- Changes against haze in rooms, flickering shadows and their trembling edges are in the code but switched off, as they have not been tested in the game yet.

If something broke, please write to us and attach `launcher.log`.
