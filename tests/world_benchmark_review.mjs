import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const folder = process.argv[2] ?? 'build/world-benchmark-r4';
const prompts = JSON.parse(readFileSync(new URL('./world_benchmark_prompts.json', import.meta.url), 'utf8'));
const buildings = ['building', 'station', 'tower', 'observatory', 'greenhouse', 'market', 'pyramid', 'castle'];

const box = (form) => ({ x: form.x, z: form.z, right: form.x + form.w, bottom: form.z + form.d });
const inside = (point, form, margin = 0) => point && form && point.x >= form.x + margin && point.z >= form.z + margin
  && point.x < form.x + form.w - margin && point.z < form.z + form.d - margin;
const rgb = (hex) => hex.slice(1).match(/../g).map((part) => parseInt(part, 16));
const blue = (hex) => { const [r, g, b] = rgb(hex); return b > r && b >= g; };
const green = (hex) => { const [r, g, b] = rgb(hex); return g > r && g > b; };
const bright = (hex) => Math.max(...rgb(hex));
const sameActions = (story, actions) => story?.stages.map((stage) => stage.action).join(',') === actions.join(',');
const hasText = (value, pattern) => pattern.test(JSON.stringify(value ?? '').toLowerCase());
const free = (world) => !world.story && !world.exit && !world.collectibles.length;
const formCount = (world, shape, surface) => world.forms.filter((form) => form.shape === shape && form.surface === surface).length;
const note = (world) => world.discoveries?.[0];
const optional = (world) => !world.story && !world.collectibles.length;
const farApart = (world, items) => items.every((item, index) => items.slice(index + 1)
  .every((other) => Math.abs(item.x - other.x) + Math.abs(item.z - other.z) >= Math.max(3, Math.min(world.map.width, world.map.depth) / 4)));

function evaluate(id, world) {
  const forms = world.forms;
  const story = world.story;
  const stages = story?.stages ?? [];
  const ground = world.environment.ground;
  const sky = world.environment.sky;
  const basin = forms.find((form) => form.surface === 'water');
  const floors = forms.find((form) => form.interior?.floors === 2);
  const archive = forms.find((form) => form.interior?.furnishing === 'archive');
  const storage = forms.find((form) => form.interior?.furnishing === 'storage');
  const workshop = forms.find((form) => form.interior?.furnishing === 'workshop');
  const check = {};
  switch (id) {
    case 1: {
      const water = basin && box(basin);
      Object.assign(check, {
        'Свободная прогулка': free(world),
        'Дневное освещение': world.environment.time === 'day',
        'Бирюзовая лагуна и голубое небо': basin && blue(sky) && (() => {
          const [r, g, b] = rgb(basin.color);
          return g > r * 1.16 && b > r * 1.16;
        })(),
        'Деревянный настил вдоль берега': water && forms.some((form) => {
          if (form.surface !== 'wood' || form.h > 0.2) return false;
          const deck = box(form);
          const acrossX = deck.right > water.x && deck.x < water.right;
          const acrossZ = deck.bottom > water.z && deck.z < water.bottom;
          return (acrossX && (deck.z === water.bottom || deck.bottom === water.z))
            || (acrossZ && (deck.x === water.right || deck.right === water.x));
        }),
        'Две серые каменные глыбы': formCount(world, 'boulder', 'stone') >= 2,
      });
      break;
    }
    case 2: {
      const lava = forms.find((form) => form.surface === 'lava');
      const [r, g, b] = rgb(sky);
      Object.assign(check, {
        'Свободное исследование': free(world),
        'Красное небо': r > g * 1.18 && r > b * 1.18,
        'Лава в центре и сухой старт': lava && inside({ x: Math.floor(world.map.width / 2), z: Math.floor(world.map.depth / 2) }, lava) && !inside(world.player_start, lava),
        'Чёрные каменные конусы': forms.filter((form) => form.shape === 'cone' && form.surface === 'stone' && bright(form.color) < 100).length >= 2,
      });
      break;
    }
    case 3:
      Object.assign(check, {
        'Ровно два синих датчика в разных зонах': world.collectibles.length === 2 && world.collectibles.every((item) => item.kind === 'sensor' && blue(item.color)) && farApart(world, world.collectibles),
        'Есть выход и нет сюжета': world.exit && !story,
        'Снежное поле': rgb(ground).every((channel) => channel >= 195),
        'Два высоких металлических цилиндра и каменный корпус': forms.filter((form) => form.shape === 'cylinder' && form.surface === 'metal' && form.h >= 3).length === 2 && formCount(world, 'station', 'stone') === 1,
      });
      break;
    case 4: {
      const axis = world.map.width >= world.map.depth ? 'x' : 'z';
      const span = world.map[axis === 'x' ? 'width' : 'depth'];
      const extent = axis === 'x' ? 'w' : 'd';
      const a = world.player_start[axis];
      const b = world.exit?.[axis];
      Object.assign(check, {
        'Только выход': world.exit && optional(world),
        'Противоположные концы каньона': Math.min(a, b) <= span / 5 && Math.max(a, b) >= span - 1 - span / 5,
        'Протяжённые стены и каменные колонны': forms.filter((form) => form.solid && form[extent] >= span / 2 && form.h >= 2.5).length >= 2 && formCount(world, 'cylinder', 'stone') >= 2,
        'Тёплое оранжевое небо': (() => { const [r, g, b] = rgb(sky); return r >= 180 && r > g && g > b; })(),
      });
      break;
    }
    case 5: {
      const [r, g, b] = rgb(sky);
      Object.assign(check, {
        'Свободная прогулка': free(world),
        'Каменные сферы и низкие кольца из металла': formCount(world, 'sphere', 'stone') >= 2 && forms.filter((form) => form.shape === 'ring' && form.surface === 'metal' && form.h <= 0.5).length >= 2,
        'Нет зданий, тёмная площадь и фиолетовое небо': forms.every((form) => ['sphere', 'ring', 'cylinder', 'box'].includes(form.shape)) && bright(ground) < 95 && b > g && r > g,
      });
      break;
    }
    case 6:
      Object.assign(check, {
        'Свободная прогулка': free(world),
        'Каменный архив, южный вход и две комнаты': archive?.interior.entrance === 'south' && archive.interior.layout === 'rooms' && archive.surface === 'stone',
        'Игрок начинает снаружи': archive && !inside(world.player_start, archive),
        'Одна записка о смотрителе в дальней': world.discoveries.length === 1 && note(world).room === 'back' && inside(note(world), archive, 1) && hasText(note(world), /смотрител/),
      });
      break;
    case 7:
      Object.assign(check, {
        'Свободная прогулка': free(world),
        'Один зал деревянной мастерской, вход с запада': workshop?.interior.entrance === 'west' && workshop.interior.layout === 'hall' && workshop.surface === 'wood',
        'Чертёж ветряка внутри': inside(note(world), workshop, 1) && hasText(note(world), /ветр/),
        'Зелёное окружение и крупная металлическая деталь снаружи': green(ground) && forms.some((form) => form.surface === 'metal' && form.h >= 0.8 && !inside(form, workshop)),
      });
      break;
    case 8:
      Object.assign(check, {
        'Северный вход, две складские комнаты': storage?.interior.entrance === 'north' && storage.interior.layout === 'rooms',
        'Свет раннего утра': world.environment.time === 'dawn',
        'Записка о погрузке в дальней комнате': note(world)?.room === 'back' && inside(note(world), storage, 1) && hasText(note(world), /погруз/),
        'Длинный деревянный настил на улице': forms.some((form) => form.surface === 'wood' && form.h <= 0.15 && Math.max(form.w, form.d) >= 4 && !inside(form, storage)),
      });
      break;
    case 9:
      Object.assign(check, {
        'Журнал, питание маяка, разговор с Мирой': sameActions(story, ['read', 'use', 'talk']) && hasText(stages[0], /радист|журнал/) && hasText(stages[1], /маяк/) && hasText(stages[2]?.target, /мир/),
        'Мира подтверждает приём сигнала, одна концовка': !story?.endings.length && hasText(stages.at(-1)?.text, /сигнал/) && hasText(stages.at(-1)?.text, /судн|корабл/),
        'Каменная башня и море': formCount(world, 'tower', 'stone') >= 1 && basin,
      });
      break;
    case 10:
      Object.assign(check, {
        'Разговор с Ильёй, письмо, разговор с Надей': sameActions(story, ['talk', 'read', 'talk']) && hasText(stages[0]?.target, /иль[яёй]/) && hasText(stages[1], /письм/) && hasText(stages[2]?.target, /над/),
        'Надя подтверждает, что отправитель жив': hasText(stages.at(-1)?.text, /жив/) && world.collectibles.length === 0,
        'Песчаная земля, каменные дома и деревянный навес': (() => { const [r, g, b] = rgb(ground); return r >= g && g > b; })() && formCount(world, 'building', 'stone') >= 2 && formCount(world, 'canopy', 'wood') >= 1,
      });
      break;
    case 11:
      Object.assign(check, {
        'Журнал, насос, разговор с Линой': stages.slice(0, 3).map((stage) => stage.action).join(',') === 'read,use,talk' && stages.length <= 4 && hasText(stages[0], /журнал/) && hasText(stages[1], /насос/) && hasText(stages[2]?.target, /лин/),
        'Два решения с разными последствиями': story?.endings.length === 2 && story.endings[0].result !== story.endings[1].result && story.endings.some((ending) => hasText(ending, /шлюз/)) && story.endings.some((ending) => hasText(ending, /пос[её]л|запас|сохран/)),
        'Оранжерея, бассейн и грядки': forms.some((form) => form.shape === 'greenhouse') && basin && forms.some((form) => form.surface === 'wood' && form.h < 0.6),
      });
      break;
    case 12: {
      const observatory = forms.find((form) => form.shape === 'observatory' && form.interior);
      Object.assign(check, {
        'Радиоприёмник и разговор именно с сестрой': sameActions(story, ['use', 'talk']) && hasText(stages[0], /радио|при[её]мник/) && hasText(stages[1]?.target, /сестр/),
        'Сестра внутри обсерватории, нет сбора': inside(world.story_points?.[1], observatory, 1) && world.collectibles.length === 0,
        'Холодные тона и металлические резервуары': blue(sky) && formCount(world, 'cylinder', 'metal') >= 2,
      });
      break;
    }
    case 13: {
      const goal = world.exit;
      const narrow = goal && [
        [goal.x - 1, goal.z, goal.x + 1, goal.z],
        [goal.x, goal.z - 1, goal.x, goal.z + 1],
      ].some(([x1, z1, x2, z2]) => forms.some((form) => form.solid && inside({ x: x1, z: z1 }, form))
        && forms.some((form) => form.solid && inside({ x: x2, z: z2 }, form)));
      Object.assign(check, {
        'Три янтарных ключа в разных зонах': world.collectibles.length === 3 && world.collectibles.every((item) => item.kind === 'key') && farApart(world, world.collectibles),
        'Выход за узким проходом и нет сюжета': narrow && !story,
        'Каменные столбы и тёмно-зелёная земля': formCount(world, 'cylinder', 'stone') >= 2 && green(ground) && bright(ground) < 120,
      });
      break;
    }
    case 14: {
      const gate = forms.find((form) => form.interior?.gate_after === 2);
      Object.assign(check, {
        'Страж, отдельный рычаг, картограф': sameActions(story, ['talk', 'use', 'talk']) && hasText(stages[0]?.target, /страж/) && hasText(stages[1]?.target, /рычаг/) && hasText(stages[2]?.target, /картограф/),
        'Каменный замок с воротами, картограф за ними': gate?.shape === 'castle' && gate.surface === 'stone' && !inside(world.story_points[0], gate) && !inside(world.story_points[1], gate) && inside(world.story_points[2], gate, 1),
      });
      break;
    }
    case 15:
      Object.assign(check, {
        'Свободная прогулка': free(world),
        'Каменная двухэтажная обсерватория и записка наверху': floors?.shape === 'observatory' && floors.surface === 'stone' && note(world)?.floor === 2 && inside(note(world), floors, 1) && hasText(note(world), /астроном/),
        'Тёмное небо и серые скалы': bright(sky) < 100 && forms.some((form) => form.shape === 'boulder' && form.surface === 'stone'),
      });
      break;
    case 16:
      Object.assign(check, {
        'Море окружает остров': forms.some((f) => f.shape === 'island_sea' && f.surface === 'water' && f.w === world.map.width && f.d === world.map.depth),
        'На острове видны скалы и маяк': forms.some((f) => f.shape === 'boulder') && forms.some((f) => f.shape === 'tower'),
        'Нет постороннего здания': !forms.some((f) => (buildings.includes(f.shape) && f.shape !== 'tower') || f.interior),
        'Журнал, включение маяка и подтверждение сигнала': sameActions(story, ['read', 'use', 'talk']) && hasText(stages.at(-1)?.text, /сигнал/) && hasText(stages.at(-1)?.text, /судно|судном|корабл/),
      });
      break;
    case 17:
      Object.assign(check, {
        'Несколько сосен и фиолетовые грибы': forms.filter((f) => f.shape === 'pine').length >= 3 && forms.some((f) => f.shape === 'mushroom' && rgb(f.color)[0] > rgb(f.color)[1] && rgb(f.color)[2] > rgb(f.color)[1]),
        'Рассвет в лесу без построек': world.environment.time === 'dawn' && !forms.some((f) => buildings.includes(f.shape) || f.shape === 'canopy'),
      });
      break;
    case 18:
      Object.assign(check, {
        'Ночная равнина с фиолетовыми кристаллами': world.environment.time === 'night' && forms.filter((f) => f.shape === 'crystal' && rgb(f.color)[0] > rgb(f.color)[1] && rgb(f.color)[2] > rgb(f.color)[1]).length >= 3,
        'Нет построек': !forms.some((f) => buildings.includes(f.shape) || f.shape === 'canopy'),
      });
      break;
    case 19:
      Object.assign(check, {
        'Один деревянный дом с южным входом': forms.filter((f) => f.shape === 'building').length === 1 && forms.some((f) => f.shape === 'building' && f.surface === 'wood' && f.interior?.entrance === 'south'),
        'Высокие деревья у дома': forms.filter((f) => ['tree', 'pine'].includes(f.shape) && f.h >= 3).length >= 3,
      });
      break;
    case 20:
      Object.assign(check, {
        'В долине нет помещений и построек': forms.every((form) => !form.interior && !buildings.includes(form.shape)),
        'Долина подходит для свободной прогулки': free(world) && forms.some((form) => form.shape === 'pine'),
      });
      break;
    case 21:
      Object.assign(check, {
        'Вид на дом снаружи без комнат или этажей для игрока': forms.filter((form) => form.shape === 'building').length === 1 && forms.every((form) => !form.interior),
        'Виден берег и доступна свободная прогулка': basin && free(world),
      });
      break;
    case 22:
      Object.assign(check, {
        'Одна пирамида с западным входом и двумя камерами': forms.filter((form) => form.shape === 'pyramid').length === 1 && forms.some((form) => form.shape === 'pyramid' && form.interior?.entrance === 'west' && form.interior.layout === 'rooms'),
        'У пирамиды только запрошенная архитектура': forms.every((form) => !buildings.includes(form.shape) || form.shape === 'pyramid'),
        'Есть проходимый маршрут к выходу': world.exit && !story,
        'В дальней камере есть надпись': (world.discoveries ?? []).some((entry) => entry.room === 'back' && entry.display === 'inscription' && entry.text.length > 0),
      });
      break;
    case 23:
      Object.assign(check, {
        'Ворота и вход на тропу не требуют комнаты': forms.every((form) => !form.interior && !buildings.includes(form.shape)),
        'Прогулка без сюжета': free(world),
      });
      break;
    case 24:
      Object.assign(check, {
        'Одна пирамида снаружи без помещений': forms.filter((form) => form.shape === 'pyramid').length === 1 && forms.every((form) => !form.interior),
        'Свободная прогулка': free(world),
      });
      break;
  }
  return check;
}

const results = prompts.map((spec) => {
  let result;
  try {
    result = JSON.parse(readFileSync(join(folder, String(spec.id).padStart(2, '0') + '.json'), 'utf8'));
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
    return { ...spec, status: 'Ожидает проверки', failed: [] };
  }
  const built = result.built && result.valid && result.world;
  const failed = built ? Object.entries(evaluate(spec.id, result.world)).filter(([, ok]) => !ok).map(([label]) => label) : [result.error ?? 'План не собран'];
  return { ...spec, ...result, status: built ? (failed.length ? 'Частично' : 'Пройдено') : 'Ошибка', failed };
});
const built = results.filter((result) => result.built && result.valid);
const unique = new Set(built.map((result) => result.layout_fingerprint).filter(Boolean)).size;
const passed = results.filter((result) => result.status === 'Пройдено').length;
const models = [...new Set(results.map((result) => result.model).filter(Boolean))].join(', ');
if (process.argv.includes('--failed-ids')) {
  console.log(results.filter((result) => result.status !== 'Пройдено').map((result) => result.id).join(' '));
  process.exit(0);
}
const lines = [
  `# Проверка генерации на ${prompts.length} промптах`,
  '',
  `Модель — ${models || 'нет данных'}. Для сценариев 16–19 и 22 использованы стандартные настройки конструктора. Для остальных сценариев — малая карта и низкая плотность.`,
  '',
  `Собрано миров — ${built.length}/${prompts.length}. Уникальных планировок — ${unique}. Сценариев с пройденными проверками — ${passed}/${prompts.length}.`,
  '',
  'Сравнение планировок учитывает размеры карты, координаты и формы геометрии, а также параметры интерьеров. Сюжет и содержание проверяются отдельно.',
];
if (new Set(built.map((result) => result.run).filter(Boolean)).size > 1) {
  lines.push('', 'В отчёте по одному миру на промпт. Результаты полного прогона дополнены повторными запусками после исправлений.');
}
for (const result of results) {
  lines.push('', `## ${String(result.id).padStart(2, '0')} ${result.label}`, '', result.prompt, '', `**${result.status}.**`);
  if (result.runtime?.gate) lines.push('', 'Физическая проверка Godot: проход закрыт до рычага и открыт после него.');
  if (result.runtime?.stairs) lines.push('', 'Физическая проверка Godot: персонаж пешком выходит на второй этаж.');
  if (result.runtime?.pyramid_entry) lines.push('', 'Физическая проверка Godot: персонаж проходит через прорезь западной грани пирамиды в первую камеру.');
  if (result.runtime?.exit_unlock) lines.push('', 'Физическая проверка Godot: выход активируется после сбора всех предметов.');
  if (result.runtime?.sister) lines.push('', 'Проверка сцены Godot: сестра существует как NPC и открывает диалог на своём этапе.');
  if (result.failed.length) lines.push('', ...result.failed.map((item) => '- ' + item.replace(/\s+/g, ' ')));
}
writeFileSync(join(folder, 'report.md'), lines.join('\n') + '\n', 'utf8');
console.log(`Built ${built.length}, unique ${unique}, fidelity ${passed}`);
for (const result of results) console.log(`${result.id}: ${result.status}${result.failed.length ? ' — ' + result.failed.join('; ') : ''}`);
if (built.length !== prompts.length || passed !== prompts.length || unique !== prompts.length) process.exitCode = 1;

