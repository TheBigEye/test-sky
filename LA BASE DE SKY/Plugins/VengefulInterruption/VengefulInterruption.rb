#===============================================================================
# Interrupción Vengativa (Vengeful Interruption)
# Plugin para La Base de Sky (Pokémon Essentials v21.1) - RPG Maker XP
#-------------------------------------------------------------------------------
# CUÁNDO SE ACTIVA
#   La habilidad del portador (pensada para Venduck) se "engancha" en el mismo
#   punto de código que usa Anticipo (Quick Guard) para proteger, pero en su
#   versión como habilidad: el handler Battle::AbilityEffects::MoveBlocking
#   que comparten DAZZLING / QUEENLYMAJESTY / ARMORTAIL (Cola Armadura).
#   Ese handler se ejecuta en Battler#pbUseMove_FailByBlockingEffect? justo
#   DESPUÉS de anunciarse el movimiento rival ("¡X usó Y!") y ANTES de que el
#   movimiento se ejecute. Por tanto detecta el INTENTO de usar un movimiento
#   con prioridad, no solo el impacto.
#
# QUÉ HACE (por defecto, tal como se pidió: "quitar la protección y poner daño")
#   1. Si el rival usa un movimiento con prioridad efectiva > 0
#      (incluye ajustes de habilidades/objetos como Prankster, Gale Wings o
#       Triage, igual que hace pbCalculatePriority / Anticipo) y ese movimiento
#      tiene como objetivo a Venduck o a un aliado de Venduck:
#   2. Venduck muestra su habilidad y una descarga psíquica daña al USUARIO
#      del movimiento de prioridad: 1/8 de sus PS máximos (12,5 %).
#   3. El movimiento de prioridad NO se bloquea: se ejecuta normalmente
#      (salvo que el daño anterior debilite al usuario, en cuyo caso su
#      movimiento ya no puede ejecutarse). Esto es lo contrario de Anticipo,
#      que pone PBEffects::QuickGuard en el bando y anula el movimiento.
#
#   Una sola vez por uso del movimiento rival (no una por golpe en los
#   movimientos de golpes múltiples).
#
# INTERACCIONES / LÍMITES INTENCIONADOS
#   - Se suprime si la habilidad de Venduck está suprimida/inactiva
#     (Mold Breaker del rival, Gastroacid, Neutralizing Gas, etc.), igual que
#     Dazzling/Cola Armadura, porque el handler solo se llama con
#     abilityActive?.
#   - Un atacante con Magic Guard no recibe el daño (takesIndirectDamage?).
#   - El daño es directo por PS (como Rough Skin / Rocky Helmet): no lo
#     detienen Substitute ni Protect, porque la descarga psíquica responde a
#     la detección del intento. Sí puede curarse con bayas de daño (p. ej.
#     Sitrus) vía pbItemHPHealCheck, y debilitará al rival si llega a 0 PS.
#   - Movimientos de prioridad que solo benefician al propio bando rival
#     (Protect, Tailwind, Helping Hand a un aliado rival...) NO disparan la
#     habilidad: sus objetivos no están en el bando de Venduck.
#   - Por defecto también reacciona ante movimientos de estado con prioridad
#     contra Venduck/aliado (p. ej. Thunder Wave con Prankster). Si solo
#     quieres daño ante movimientos dañinos, pon ONLY_DAMAGING_MOVES = true.
#
# CÓMO CAMBIARLO
#   - Bloquear además el movimiento (variante "Armor Tail vengativa"):
#         BLOCK_MOVE = true
#     (con true, devolverá true en MoveBlocking y el motor cancelará el
#      movimiento rival, mostrando además el mensaje ¡X no puede usar Y!)
#   - Cambiar el porcentaje: DAMAGE_DIVISOR = 8  ->  1/8 (12,5 %)
#         DAMAGE_DIVISOR = 4  ->  1/4 (25 %)    DAMAGE_DIVISOR = 10 -> 10 %
#     (también puedes usar la fracción con DAMAGE_NUMERATOR / DAMAGE_DENOMINATOR
#      si prefieres, p. ej. 1/6)
#===============================================================================

module VengefulInterruption
  #--- Configuración (toca solo esto) -----------------------------------------
  DAMAGE_NUMERATOR   = 1     # Daño = PS máximos del rival * NUMERATOR / DENOMINATOR
  DAMAGE_DENOMINATOR = 8     # 1/8 = 12,5 % (como Rocky Helmet / Iron Barbs)
  BLOCK_MOVE         = false # false = el movimiento rival sigue ejecutándose
                             # true  = además se cancela (como Cola Armadura)
  ONLY_DAMAGING_MOVES = false # true = ignorar movimientos de estado con prioridad
  TRIGGER_ON_ALLY_TARGET = true # true = también salta si la prioridad va a un aliado
  #----------------------------------------------------------------------------

  # Prioridad efectiva del movimiento que se está usando AHORA.
  # Replica el cálculo de Battle#pbCalculatePriority (la misma "llave" que usa
  # Anticipo: battle.choices[idx][4] > 0): prioridad base del movimiento +
  # PriorityChange de la habilidad del usuario + PriorityChange de su objeto.
  # Se recalcula porque en movimientos llamados (Metronome, Sleep Talk,
  # Mirror Move...) battle.choices puede guardar la prioridad del movimiento
  # original elegido, no la del movimiento llamado.
  def self.effective_priority(battle, user, move)
    pri = move.pbPriority(user)
    if user.abilityActive?
      pri = Battle::AbilityEffects.triggerPriorityChange(user.ability, user, move, pri)
    end
    if user.itemActive?
      pri = Battle::ItemEffects.triggerPriorityChange(user.item, user, move, pri)
    end
    return pri
  end

  # ¿Al menos un objetivo del movimiento rival pertenece al bando del portador?
  def self.targets_bearer_side?(bearer, user, targets)
    return false if !targets || targets.empty?
    targets.each do |t|
      next if t.nil?
      # Mismo bando que el portador: opuestos al usuario pertenecen al bando
      # contrario al atacante; si además no son opuestos al portador, son
      # el portador o un aliado suyo en dobles/triples.
      next if !t.opposes?(user)
      next if TRIGGER_ON_ALLY_TARGET == false && t.index != bearer.index
      return true
    end
    return false
  end
end

Battle::AbilityEffects::MoveBlocking.add(:VENGEFULINTERRUPTION,
  proc { |ability, bearer, user, targets, move, battle|
    #--- Condiciones de activación -------------------------------------------
    next false if !bearer || bearer.fainted?
    next false if !user || user.fainted?
    next false if !bearer.opposes?(user)                 # Solo ante rivales
    next false if VengefulInterruption::ONLY_DAMAGING_MOVES && !move.damagingMove?
    next false if VengefulInterruption.effective_priority(battle, user, move) <= 0
    next false if !VengefulInterruption.targets_bearer_side?(bearer, user, targets)

    #--- Castigo psíquico -----------------------------------------------------
    block_move = VengefulInterruption::BLOCK_MOVE ? true : false
    if user.takesIndirectDamage?
      amount = user.totalhp * VengefulInterruption::DAMAGE_NUMERATOR /
               VengefulInterruption::DAMAGE_DENOMINATOR
      amount = 1 if amount < 1
      battle.pbShowAbilitySplash(bearer)
      battle.scene.pbDamageAnimation(user)
      user.pbReduceHP(amount, false)
      if Battle::Scene::USE_ABILITY_SPLASH
        battle.pbDisplay(_INTL("¡{1} sufrió daño!", user.pbThis))
      else
        battle.pbDisplay(_INTL("¡{1} sufrió daño por parte de la habilidad {3} de {2}!",
                              user.pbThis, bearer.pbThis(true), bearer.abilityName))
      end
      battle.pbHideAbilitySplash(bearer)
      user.pbItemHPHealCheck
      user.pbFaint if user.fainted?
    end
    next block_move
  }
)

# La IA no necesita un ranking especial para que funcione (por defecto no
# tratará la prioridad contra Venduck como un movimiento bloqueado, que es
# lo correcto con BLOCK_MOVE = false). Se registra uno neutro para que la
# habilidad tenga puntuación definida si la IA la evalúa como portador.
if defined?(Battle::AI) && defined?(Battle::AI::Handlers) && Battle::AI::Handlers.const_defined?(:AbilityRanking)
  Battle::AI::Handlers::AbilityRanking.add(:VENGEFULINTERRUPTION,
    proc { |ability, score, battler, ai|
      next score
    }
  )
end

#===============================================================================
# ESCENARIO DE PRUEBA / DEMO (solo para desarrollo y demostraciones)
#-------------------------------------------------------------------------------
# Acceso rápido sin tocar mapas del editor:
#   1) En partida (modo debug, el de RPG Maker XP / Game.exe sin compilar),
#      pulsa F9 para abrir el menú debug.
#   2) Elige "★ DEMO Venduck: Interrupción Vengativa...".
#   3) Elige la demo 1v1 o 2v2. Se guarda tu equipo actual, se pone el equipo
#      de prueba, se lanza el combate y, al terminar, se restaura tu equipo.
#
# También puedes llamarlo desde un evento del editor (The RPG Maker XP map
# editor -> comando "Llamar a un script" / Call Script):
#     pbVenduckDemo1v1
#     pbVenduckDemo2v2
#===============================================================================

def venduck_demo_make_pokemon(species, level, move_ids, ability = nil, item = nil)
  pkmn = Pokemon.new(species, level, $player, false)
  pkmn.moves.clear
  move_ids.each { |m| pkmn.moves.push(Pokemon::Move.new(m)) }
  GameData::Stat.each_main { |s| pkmn.iv[s.id] = 31 }
  pkmn.ability = ability if ability
  pkmn.item = item if item
  pkmn.calc_stats
  pkmn.heal
  return pkmn
end

def venduck_demo_party_1v1
  venduck = venduck_demo_make_pokemon(
    :VENDUCK, 50,
    [:PSYCHIC, :SCALD, :HYDROPUMP, :ZENHEADBUTT],
    :VENGEFULINTERRUPTION
  )
  # Un segundo Pokémon de apoyo por si Venduck cae (no entra en el 1v1 inicial).
  psyduck = venduck_demo_make_pokemon(
    :PSYDUCK, 50,
    [:CONFUSION, :WATERPULSE, :DISABLE, :AMNESIA]
  )
  return [venduck, psyduck]
end

def venduck_demo_party_2v2
  venduck = venduck_demo_make_pokemon(
    :VENDUCK, 50,
    [:PSYCHIC, :SCALD, :HYDROPUMP, :ZENHEADBUTT],
    :VENGEFULINTERRUPTION
  )
  ally = venduck_demo_make_pokemon(
    :PSYDUCK, 50,
    [:CONFUSION, :WATERPULSE, :PROTECT, :DISABLE]
  )
  return [venduck, ally]
end

def venduck_demo_foe_single_fallback
  # Solo se usa si el entrenador de prueba no está compilado desde
  # PBS/trainers.txt (p. ej. si solo copiaste el plugin). Un único rival
  # salvaje: con varios Pokémon salvajes el motor convertiría el combate
  # en un doble/triple simultáneo, no en relevos 1v1.
  venduck_demo_make_pokemon(:DRAGONITE, 50, [:EXTREMESPEED, :QUICKATTACK])
end

def venduck_demo_foes_2v2
  [
    venduck_demo_make_pokemon(:LUCARIO,   50, [:BULLETPUNCH, :VACUUMWAVE]),
    venduck_demo_make_pokemon(:AZUMARILL, 50, [:AQUAJET, :JETPUNCH]),
  ]
end

def venduck_demo_backup_party
  return if $venduck_demo_old_party
  begin
    $venduck_demo_old_party = Marshal.load(Marshal.dump($player.party))
  rescue Exception
    $venduck_demo_old_party = nil
  end
end

def venduck_demo_restore_party
  return if !$venduck_demo_old_party || $venduck_demo_old_party.empty?
  $player.party.clear
  $venduck_demo_old_party.each { |pkmn| $player.party.push(pkmn) }
  $venduck_demo_old_party = nil
end

def venduck_demo_set_party(party)
  venduck_demo_backup_party
  $player.party.clear
  party.each do |pkmn|
    $player.party.push(pkmn)
    $player.pokedex.register(pkmn) if $player.pokedex
    $player.pokedex.set_owned(pkmn.species) if $player.pokedex
    $player.pokedex.set_seen(pkmn.species) if $player.pokedex
  end
  $player.heal_party if $player.respond_to?(:heal_party)
end

def pbVenduckDemo1v1
  return if !$player
  venduck_demo_set_party(venduck_demo_party_1v1)
  setBattleRule("1v1")
  setBattleRule("canLose")
  $game_temp.encounter_type = nil if $game_temp
  # Rival como ENTRENADOR (PBS/trainers.txt: YOUNGSTER,VenduckDemo) para que
  # sus 3 Pokémon entren por relevos en un 1v1 normal. Con Pokémon salvajes
  # multiples el motor los pondría a todos activos a la vez (doble/triple).
  trainer = pbLoadTrainer(:YOUNGSTER, "VenduckDemo")
  if trainer
    TrainerBattle.start(trainer)
  else
    pbMessage(_INTL("No se encontró el entrenador de prueba (PBS/trainers.txt). Comprueba que los PBS están compilados y usa el rival salvaje de reserva."))
    WildBattle.start(venduck_demo_foe_single_fallback)
  end
  venduck_demo_restore_party
end

def pbVenduckDemo2v2
  return if !$player
  venduck_demo_set_party(venduck_demo_party_2v2)
  setBattleRule("2v2")
  setBattleRule("canLose")
  $game_temp.encounter_type = nil if $game_temp
  WildBattle.start(*venduck_demo_foes_2v2)
  venduck_demo_restore_party
end

#--- Entradas en el menú debug (F9) -------------------------------------------
if defined?(MenuHandlers)
  MenuHandlers.add(:debug_menu, :venduck_demo_menu, {
    "name"        => _INTL("★ DEMO Venduck: Interrupción Vengativa..."),
    "parent"      => :main,
    "description" => _INTL("Combates de prueba 1v1 y 2v2 contra rivales que solo usan movimientos con prioridad."),
    "always_show" => false
  })

  MenuHandlers.add(:debug_menu, :venduck_demo_1v1, {
    "name"        => _INTL("Demo 1v1: prioridad contra Venduck"),
    "parent"      => :venduck_demo_menu,
    "description" => _INTL("Venduck recibe 1/8 de daño psíquico por cada movimiento con prioridad rival. Tu equipo se restaura al terminar."),
    "effect"      => proc {
      pbVenduckDemo1v1
      next false
    }
  })

  MenuHandlers.add(:debug_menu, :venduck_demo_2v2, {
    "name"        => _INTL("Demo 2v2: prioridad contra su aliado"),
    "parent"      => :venduck_demo_menu,
    "description" => _INTL("Combate doble: Venduck también castiga la prioridad aunque vaya dirigida a su compañero."),
    "effect"      => proc {
      pbVenduckDemo2v2
      next false
    }
  })

  MenuHandlers.add(:debug_menu, :venduck_demo_get_party, {
    "name"        => _INTL("Solo darme el equipo de prueba 1v1"),
    "parent"      => :venduck_demo_menu,
    "description" => _INTL("Sustituye tu equipo por Venduck + Psyduck (se guarda el anterior y puedes restaurarlo con la opción siguiente)."),
    "effect"      => proc {
      venduck_demo_set_party(venduck_demo_party_1v1)
      pbMessage(_INTL("Equipo de prueba listo. Usa «Restaurar mi equipo (demo)» para recuperar el anterior."))
      next false
    }
  })

  MenuHandlers.add(:debug_menu, :venduck_demo_restore, {
    "name"        => _INTL("Restaurar mi equipo (demo)"),
    "parent"      => :venduck_demo_menu,
    "description" => _INTL("Recupera el equipo guardado antes de la demo, si lo hay."),
    "effect"      => proc {
      if $venduck_demo_old_party && !$venduck_demo_old_party.empty?
        venduck_demo_restore_party
        pbMessage(_INTL("Tu equipo anterior ha sido restaurado."))
      else
        pbMessage(_INTL("No hay ningún equipo de demo guardado para restaurar."))
      end
      next false
    }
  })
end
