# Farm Ricochet Native Nim Bot (Ultra-Light)

Bot autônomo de alta performance para o jogo **Farm Ricochet**, reescrito em **Nim 2.2** com gerenciamento de memória ORC (`--mm:orc`), consumo ultra-baixo de RAM (< 15MB) e 100% de paridade com as versões em Go e Rust.

## Funcionalidades
- **Campanha Automática**: Progressão de fases com cálculo dinâmico de tempo e multiplicador de velocidade.
- **Gestão de Sessão**: Acquire e heartbeat periódico de lease de sessão.
- **Dashboard e API HTTP**: Endpoint `/api/status` na porta 3013 com métricas em tempo real e interface web integrada.
- **Furtividade Anti-Detecção**: Jitter orgânico contínuo em todos os loops e pausas de pacing humano.
- **Multi-Contas**: Suporte a execução de múltiplas contas simultâneas via `accounts.json`.

## Compilação

### Linux (Cross-compilação com Zig):
```bash
nim c --os:linux --cpu:amd64 --gcc.exe:zigcc-linux-gnu.bat --gcc.linkerexe:zigcc-linux-gnu.bat -d:ssl -d:release -o:farmbot-linux-nim main.nim
```

### Windows:
```bash
nim c -d:ssl -d:release -o:farmbot-nim.exe main.nim
```

## Mini IA especialista neste programa

Este programa tem uma mini IA dentro dele (`mini_ia.nim`), especialista somente nele: nao conversa, nao sabe do mundo e nao muda nenhuma regra do programa. Ela le medidas internas e ajusta o intervalo do heartbeat da sessao (lease), dentro do limite 15000..60000 ms (padrao 30000 sem dados, comportamento atual preservado). Pesos ternarios -1/0/+1 (1,58 bit, empacotados 5 por byte), inferencia por soma/subtracao e aprendizado com o resultado do ajuste (`registrarResultado`). Teste: `nim c --mm:orc -d:release -r testar_mini_ia.nim`.

**Log da mini IA:** cada aprendizado anexa uma linha legível em
`mini_ia.log` (caminho parametrizável em `novaMiniIa*(caminhoLog)`):
`ts=<epoch> entradas=<csv> ajuste=<saida> resultado=bom|ruim pesos=<hex ternário>`.
Ao abrir, a mini IA relê o log e retoma os pesos da última linha
válida, sem perder o que coletou; apagar o arquivo zera o aprendizado.
Aprendizado ligado no loop: o sinal e o resultado real de cada
heartbeat da sessao (`heartbeatSessionLease` ok = bom, falha = ruim),
com falhas/oks recentes e latencia medida alimentando as entradas.
