/* seguranca.js — ativar e desativar a verificação em duas etapas (2FA) */
(function () {
  const $ = id => document.getElementById(id);
  const status = $('sec-status');
  const msg = $('sec-msg');
  const blocoDesativado = $('sec-desativado');
  const blocoAtivo = $('sec-ativo');
  const blocoConfigurar = $('sec-configurar');
  const botaoIniciar = $('btn-iniciar');
  const formAtivar = $('form-ativar');
  const formDesativar = $('form-desativar');

  function mostrar(texto, erro = false) {
    msg.textContent = texto;
    msg.classList.toggle('sec__msg--erro', erro);
    msg.classList.remove('hidden');
  }

  function desenhar(ativo) {
    status.textContent = ativo ? 'Ativa' : 'Desativada';
    status.className = ativo ? 'pill pill--green' : 'pill pill--gold';
    blocoAtivo.classList.toggle('hidden', !ativo);
    blocoDesativado.classList.toggle('hidden', ativo);
    if (ativo) blocoConfigurar.classList.add('hidden');
  }

  async function atualizar() {
    const usuario = await Auth.validarSessao();
    desenhar(Boolean(usuario && usuario.totp_ativo));
  }

  const codigoValido = valor => /^\d{6}$/.test(valor);

  botaoIniciar.addEventListener('click', async () => {
    botaoIniciar.disabled = true;
    msg.classList.add('hidden');
    try {
      const dados = await Auth.configurar2fa();
      if (typeof dados.qrcode !== 'string' || !dados.qrcode.startsWith('data:image/png;base64,')) {
        throw new Error('A API retornou um QR code inválido.');
      }
      $('sec-qrcode').src = dados.qrcode;
      $('sec-segredo').textContent = dados.segredo;
      blocoConfigurar.classList.remove('hidden');
      $('ativar-codigo').focus();
    } catch (falha) {
      mostrar(falha.message, true);
    } finally {
      botaoIniciar.disabled = false;
    }
  });

  formAtivar.addEventListener('submit', async evento => {
    evento.preventDefault();
    const codigo = $('ativar-codigo').value.trim();
    if (!codigoValido(codigo)) return mostrar('Digite os 6 dígitos do código do app.', true);
    try {
      await Auth.ativar2fa(codigo);
      $('ativar-codigo').value = '';
      $('sec-qrcode').removeAttribute('src');
      $('sec-segredo').textContent = '';
      await atualizar();
      mostrar('Verificação em duas etapas ativada. No próximo login, o código será pedido.');
    } catch (falha) {
      mostrar(falha.message, true);
    }
  });

  formDesativar.addEventListener('submit', async evento => {
    evento.preventDefault();
    const senha = $('desativar-senha').value;
    const codigo = $('desativar-codigo').value.trim();
    if (!senha) return mostrar('Informe a senha atual.', true);
    if (!codigoValido(codigo)) return mostrar('Digite os 6 dígitos do código do app.', true);
    try {
      await Auth.desativar2fa(senha, codigo);
      $('desativar-senha').value = '';
      $('desativar-codigo').value = '';
      await atualizar();
      mostrar('Verificação em duas etapas desativada.');
    } catch (falha) {
      mostrar(falha.message, true);
    }
  });

  atualizar().catch(falha => mostrar(falha.message, true));
})();
