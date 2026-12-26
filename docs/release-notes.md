## Главное в 1.8.6 против 1.8.1

- Больше кадров. На GTX 1650 в режиме «Баланс» за рулём среди высоток теперь около 20 настоящих FPS с генератором на 3x (замер на одном ПК). С 6x на 1–2 меньше, после 50 минут езды 17–19.
- Генератор кадров меньше нагружает видеокарту, ей остаётся больше времени на настоящие кадры.
- С VSync генератор больше не рисует картинок, которые экран не успеет показать. Без VSync он, как и раньше, делает столько, сколько вы выбрали. На экране 60 Гц хватает 3x: настоящих кадров с ним чуть больше.
- Тень под машиной и за ней в движении почти не рвётся. Руки, столбы и решётки на придуманных кадрах стали целее.
- Намного меньше мигают стены, дорога, края крыш вдали, стёкла, бамперы и краска машин.
- Улица днём больше не темнеет, когда в кадре нет неба.
- После открытия карты и смены режима апскейлера FPS больше не проседает до выхода из игры.
- В долгой игре драйвер больше не копит память видеокарты. На GTX 1650 за четверть часа езды это около 90 МБ. Работает на картах меньше 7 ГБ и без Resizable BAR.
- На картах с 4 ГБ в долгой езде то, из чего рисуется картинка, по возможности остаётся в памяти видеокарты: кадр короче примерно на 3 мс. На картах побольше так остаются текстуры дороги.
- Меньше долгих рывков на скорости и при загрузке новых мест.
- Машины вблизи и фасады домов стали чуть легче для видеокарты.
- Предел кадров теперь до 240.
- Катсцены: чёрные полосы сверху и снизу стоят на месте, картинка не рвётся на склейках и при рывках камеры.
- Новая страница «Графика» > «Под мой ПК»: лаунчер смотрит на видеокарту, процессор, память и монитор и подбирает настройки. Свои можно вернуть одной кнопкой.
- Новые игроки сразу получают настройки под свой компьютер. Если вы уже играли, ваши настройки останутся.
- F9 честнее говорит, что держит FPS: видеокарта, процессор или ограничение кадров.
- Со следующего обновления вместе с лаунчером меняется и README_RU.txt. В этот раз новый лежит в архиве.

### Не проверено

- Всё проверялось на одном компьютере с GTX 1650. Карт RTX, AMD и Intel у нас нет. Если на вашей что-то не так, напишите.
- RTX: трассировка лучей должна занимать меньше памяти карты. Режима «Лёгкая» больше нет, вместо него работают RT-ядра.
- AMD: движок пропускает шаг трассировки, который мог подвесить карту.
- Карты без Resizable BAR: движок сам освобождает память, из-за нехватки которой игра могла вставать.

Что ещё не идеально: сетка забора вплотную к камере на придуманных кадрах зернистая, у самого края экрана на большой скорости бывает рваный кусочек, в стёклах близких машин изредка вспыхивает пятно на один кадр. В быстрой нарезке под титры в начале игры люди и земля могут пару секунд оставаться без текстур.

---

## What is new in 1.8.6, compared with 1.8.1

- More frames. On a GTX 1650 in "Balanced", driving among the tall buildings now gives about 20 real FPS with the frame generator at 3x (measured on one PC). At 6x it is 1 to 2 less, and 17 to 19 after 50 minutes of driving.
- The frame generator asks less of the card, which leaves it more time for real frames.
- With VSync the frame generator no longer draws pictures the screen has no time to show. Without VSync it makes as many as you chose, as before. On a 60 Hz screen 3x is enough and gives slightly more real frames.
- The shadow under and behind a car hardly tears in motion any more. Arms, poles and railings hold together better on the pictures in between.
- Walls, the road, far roof edges, and the glass, bumpers and paint of cars flicker much less.
- A street by day no longer goes dark when there is no sky in the picture.
- Opening the map and changing the upscaler's mode no longer lowers the frame rate until you leave the game.
- In long play the driver no longer gathers more and more of the card's memory. On a GTX 1650 that is about 90 MB in a quarter of an hour of driving. This works on cards with less than 7 GB and on those without Resizable BAR.
- On cards with 4 GB what the picture is drawn with now stays in the card's memory on a long drive where there is room: a frame is about 3 ms shorter. On larger cards the road's textures stay that way.
- Fewer long stutters at speed and where new places load.
- Near cars and house fronts are a little lighter for the card.
- The frame cap now goes up to 240.
- Cutscenes: the black bars above and below stay in place, and the picture does not tear at cuts and quick camera moves.
- New page Graphics > For my PC: the launcher looks at your card, processor, memory and screen and picks the settings. One button brings yours back.
- New players start with settings for their own PC. If you have played already, your settings stay.
- F9 is more honest about what holds the frame rate: the card, the processor or the cap.
- From the next update on, README_RU.txt is replaced together with the launcher. This time the new one is in the archive.

### Not tested

- All of this was tested on one PC with a GTX 1650. We have no RTX, AMD or Intel card. If something is wrong on yours, please write.
- RTX: ray tracing should take less of the card's memory. The mode "Light" is gone, the RT cores do its work.
- AMD: the engine leaves out a step of ray tracing that could hang the card.
- Cards without Resizable BAR: the engine now frees memory. Without it the game could freeze.

Not perfect yet: the mesh of a fence right in front of the camera looks grainy on the pictures in between, a small torn piece can show at the very edge of the screen at high speed, and a spot may flash for one frame in the windows of near cars. In the quick cuts under the opening credits people and the ground can stay without textures for a second or two.
