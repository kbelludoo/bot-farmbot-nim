## Mini IA especialista do bot-farmbot-nim: entende somente deste
## programa, nao conversa e nao sabe do mundo. Ela ajusta
## o intervalo do heartbeat da sessao (lease), dentro do limite
## 15000..60000 ms (padrao 30000 sem dados).
##
## Pesos ternarios -1/0/+1 (1,58 bit estilo BitNet), empacotados
## 5 por byte; inferencia e soma/subtracao. O aprendizado usa
## pesos-sombra float e requantiza: ajuste que funcionou reforca
## o peso, o que nao funcionou enfraquece. Nenhuma regra do
## programa muda: so o parametro interno acima, com limite.

import std/[math, os, strutils, times]

const
  AjusteBase* = 30000
  AjusteMinimo* = 15000
  AjusteMaximo* = 60000
  AjustePasso* = 8000
  NumMedidas* = 4

type
  MedidasFarmbot* = object
    falhasHeartbeat*: float  ## falhas recentes de heartbeat da sessao
    latenciaApiMs*: float  ## latencia da API em ms
    heartbeatsOk*: float  ## heartbeats recentes com sucesso
    contasAtivas*: float  ## contas ativas no processo
  MiniIaFarmbot* = object
    sombra: array[NumMedidas, float]
    pesos*: array[NumMedidas, int]  ## ternarios: -1, 0 ou +1
    caminhoLog*: string  ## log legivel do aprendizado ("" desliga)

proc carregarLog*(ia: var MiniIaFarmbot)
proc gravarLog(ia: MiniIaFarmbot, m: MedidasFarmbot, funcionou: bool)

proc novaMiniIaFarmbot*(caminhoLog = "mini_ia.log"): MiniIaFarmbot =
  ## Pesos iniciais de especialista deste programa.
  result.pesos = [1, 1, -1, 0]
  for i in 0 ..< NumMedidas:
    result.sombra[i] = result.pesos[i].float
  result.caminhoLog = caminhoLog
  result.carregarLog()

proc vetor(m: MedidasFarmbot): array[NumMedidas, float] =
  ## Medidas internas normalizadas 0..1 pela referencia de cada uma.
  [
    clamp(m.falhasHeartbeat / 5.0, 0.0, 1.0),
    clamp(m.latenciaApiMs / 2000.0, 0.0, 1.0),
    clamp(m.heartbeatsOk / 5.0, 0.0, 1.0),
    clamp(m.contasAtivas / 4.0, 0.0, 1.0),
  ]

proc intervaloHeartbeatMs*(ia: MiniIaFarmbot, m: MedidasFarmbot,
                 base = AjusteBase): int =
  ## Ajuste com limite explicito; sem dados (medidas zeradas)
  ## devolve a base, preservando o comportamento atual.
  let x = vetor(m)
  var soma = 0.0
  for i in 0 ..< NumMedidas:
    soma += ia.pesos[i].float * x[i]  # soma/subtracao, sem multiplicar peso
  clamp(base + int(soma * AjustePasso.float), AjusteMinimo, AjusteMaximo)

proc registrarResultado*(ia: var MiniIaFarmbot, m: MedidasFarmbot,
                         funcionou: bool) =
  ## Aprende com o resultado do ajuste e requantiza para ternario.
  let x = vetor(m)
  let sinal = if funcionou: 1.0 else: -1.0
  for i in 0 ..< NumMedidas:
    if ia.pesos[i] != 0:
      ia.sombra[i] += 0.2 * sinal * ia.pesos[i].float * x[i]
    else:
      ia.sombra[i] += 0.2 * sinal * x[i]
    ia.sombra[i] = clamp(ia.sombra[i], -1.5, 1.5)
    ia.pesos[i] = if ia.sombra[i] > 0.33: 1
                  elif ia.sombra[i] < -0.33: -1
                  else: 0
  ia.gravarLog(m, funcionou)

type
  CicloAprendizadoFarmbot* = object
    ## Liga o ajuste ao resultado real do ciclo que o usou:
    ## ajusteDoCiclo guarda as medidas, fecharCiclo aprende com
    ## o sinal real (heartbeat ok/falha) e grava no log.
    ia*: MiniIaFarmbot
    medidas: MedidasFarmbot
    aguardando*: bool

proc novoCicloAprendizadoFarmbot*(caminhoLog = "mini_ia.log"):
    CicloAprendizadoFarmbot =
  result.ia = novaMiniIaFarmbot(caminhoLog)

proc ajusteDoCiclo*(c: var CicloAprendizadoFarmbot,
                    m: MedidasFarmbot): int =
  c.medidas = m
  c.aguardando = true
  c.ia.intervaloHeartbeatMs(m)

proc fecharCiclo*(c: var CicloAprendizadoFarmbot, funcionou: bool) =
  ## Sem ciclo aguardando nao aprende nada; falha de escrita do
  ## log ja e engolida em gravarLog e nunca derruba o programa.
  if c.aguardando:
    c.aguardando = false
    c.ia.registrarResultado(c.medidas, funcionou)

proc empacotarTernario*(pesos: openArray[int]): seq[byte] =
  ## Pesos -1/0/+1 empacotados 5 por byte (base 3, 1,6 bit/peso).
  var i = 0
  while i < pesos.len:
    var valor = 0
    var mult = 1
    for j in 0 ..< 5:
      if i + j < pesos.len:
        valor += (clamp(pesos[i + j], -1, 1) + 1) * mult
      mult *= 3
    result.add(byte(valor))
    i += 5

proc desempacotarTernario*(bytes: openArray[byte],
                           quantidade: int): seq[int] =
  for n in 0 ..< quantidade:
    var valor = int(bytes[n div 5])
    for _ in 0 ..< (n mod 5): valor = valor div 3
    result.add(valor mod 3 - 1)

proc pesosEmpacotados*(ia: MiniIaFarmbot): seq[byte] =
  empacotarTernario(ia.pesos)

proc hexDe(bytes: openArray[byte]): string =
  const digitos = "0123456789abcdef"
  for b in bytes:
    result.add(digitos[int(b) div 16])
    result.add(digitos[int(b) mod 16])

proc carregarLog*(ia: var MiniIaFarmbot) =
  ## Rele o log e retoma os pesos da ultima linha valida.
  ## Ausente ou corrompido: mantem os pesos iniciais, sem crash.
  ## Apagar o arquivo zera o aprendizado.
  if ia.caminhoLog.len == 0 or not fileExists(ia.caminhoLog): return
  var achou = false
  var pesos: seq[int]
  try:
    for linha in lines(ia.caminhoLog):
      let pos = linha.find("pesos=")
      if pos < 0: continue
      let hex = linha[pos + 6 .. ^1].strip()
      if hex.len == 0 or hex.len mod 2 != 0: continue
      var bytes: seq[byte]
      var ok = true
      var i = 0
      while i < hex.len:
        try: bytes.add(byte(parseHexInt(hex[i .. i + 1])))
        except ValueError: ok = false; break
        i += 2
      if not ok or bytes.len * 5 < NumMedidas: continue
      let lidos = desempacotarTernario(bytes, NumMedidas)
      var valido = true
      for p in lidos:
        if p < -1 or p > 1: valido = false
      if valido:
        pesos = lidos
        achou = true
  except IOError, OSError:
    return
  if achou:
    for i in 0 ..< NumMedidas:
      ia.pesos[i] = pesos[i]
      ia.sombra[i] = pesos[i].float

proc gravarLog(ia: MiniIaFarmbot, m: MedidasFarmbot, funcionou: bool) =
  ## Anexa uma linha legivel por aprendizado: IA ou programador
  ## le depois e a mini IA nao perde o que coletou ao reiniciar.
  ## So medidas internas normalizadas, sem segredo nem conta.
  if ia.caminhoLog.len == 0: return
  let x = vetor(m)
  var entradas: seq[string]
  for v in x: entradas.add(formatFloat(v, ffDecimal, 3))
  let linha = "ts=" & $int(epochTime()) &
    " entradas=" & entradas.join(",") &
    " ajuste=" & $ia.intervaloHeartbeatMs(m) &
    " resultado=" & (if funcionou: "bom" else: "ruim") &
    " pesos=" & hexDe(ia.pesosEmpacotados())
  try:
    let f = open(ia.caminhoLog, fmAppend)
    f.writeLine(linha)
    f.close()
  except IOError, OSError:
    discard  # log nunca derruba o programa
