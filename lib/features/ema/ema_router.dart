// lib/features/ema/ema_router.dart

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/export/drive_upload.dart';
import '../forms/eating/eating_form_screen.dart';
import '../forms/sleeping/sleeping_form_screen.dart';
import 'ema_config.dart';
import 'ema_prompt.dart';
import 'ema_prompt_screen.dart';
import 'ema_repository.dart';
import 'ema_service.dart';
import 'exercise_prompt_screen.dart';
import 'morning_watcher.dart';

/// Abre la pantalla que corresponde a un aviso: el registro de sueño, el de
/// comida, la pregunta de ejercicio o el aviso aleatorio.
Future<void> openEmaPrompt(
  NavigatorState navigator,
  int promptId, {
  int? recallMinutes,
  EmaRepository? repository,
}) async {
  recallMinutes ??= await _savedRecallMinutes();
  // El aviso de sueño puede haber saltado antes de su hora (desbloqueo).
  await MorningWatcher.syncFired(repository ?? EmaRepository());
  final prompt = await (repository ?? EmaRepository()).getById(promptId);
  if (prompt == null) return;

  final Widget screen = switch (prompt.kind) {
    EmaKind.sleep => SleepingFormScreen(participantId: prompt.participantId, emaPromptId: promptId),
    EmaKind.meal => EatingFormScreen(participantId: prompt.participantId, emaPromptId: promptId),
    EmaKind.exercise => ExercisePromptScreen(promptId: promptId),
    EmaKind.random || EmaKind.test => EmaPromptScreen(promptId: promptId, recallMinutes: recallMinutes),
  };
  if (prompt.isOpenAt(DateTime.now()) && !prompt.kind.isRandomLike && prompt.kind != EmaKind.exercise) {
    await (repository ?? EmaRepository()).markOpened(promptId, DateTime.now());
  }
  await navigator.push(MaterialPageRoute(builder: (_) => screen));
  // La notificación se queda en la barra hasta que el aviso se contesta.
  final after = await (repository ?? EmaRepository()).getById(promptId);
  if (after == null || after.status != EmaStatus.scheduled) await EmaService.dismissNotification(promptId);
  // Lo respondido sale cuanto antes hacia Google Drive, si está configurado.
  unawaited(DriveUpload.maybeUpload(prompt.participantId, minInterval: const Duration(seconds: 30)));
}

/// Periodo previo configurado para el participante (30 min si no consta).
Future<int> _savedRecallMinutes() async {
  return (await EmaConfig.load()).recallMinutes;
}
