// lib/features/ema/ema_router.dart

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_config.dart';
import '../forms/eating/eating_form_screen.dart';
import '../forms/sleeping/sleeping_form_screen.dart';
import 'ema_prompt.dart';
import 'ema_prompt_screen.dart';
import 'ema_repository.dart';
import 'exercise_prompt_screen.dart';

/// Abre la pantalla que corresponde a un aviso: el registro de sueño, el de
/// comida, la pregunta de ejercicio o el aviso aleatorio.
Future<void> openEmaPrompt(
  NavigatorState navigator,
  int promptId, {
  int? recallMinutes,
  EmaRepository? repository,
}) async {
  recallMinutes ??= await _savedRecallMinutes();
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
}

/// Periodo previo configurado para el participante (30 min si no consta).
Future<int> _savedRecallMinutes() async {
  try {
    final saved = (await SharedPreferences.getInstance()).getString('saved_study_config');
    if (saved != null) return AppStudyConfig.fromJson(saved).ema.recallMinutes;
  } catch (_) {}
  return 30;
}
