import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/models/agent_role.dart';
import 'package:vantablack_hub/services/orchestrator/intent_router.dart';

void main() {
  group('IntentRouter - especialidad', () {
    final codePrompts = [
      'Escribe una función en Dart que ordene una lista de números',
      '¿Por qué me sale un NullPointerException en mi app de Android?',
      'Crea un script de python para renombrar archivos',
      'Arréglame este código:\n```dart\nvoid main() { print(x) }\n```',
      'cómo hago un endpoint en node con express',
      'tengo un bug en main.dart línea 20',
      'Explícame qué hace git rebase',
      'necesito una consulta SQL para sumar ventas por mes',
    ];
    for (final p in codePrompts) {
      test('código: "${p.replaceAll('\n', ' ')}"', () {
        final plan = IntentRouter.route(p);
        expect(plan.role, AgentRole.code);
        expect(plan.confidence, greaterThanOrEqualTo(0.6));
      });
    }

    final reasoningPrompts = [
      'Calcula 345 * 12 + 78 paso a paso',
      'Resuelve la ecuación 2x + 5 = 17',
      'Si un tren sale a 80 km/h y otro a 60 km/h, ¿cuántos kilómetros los separan en 3 horas?',
      'Demuestra que la raíz cuadrada de 2 es irracional',
      '¿Cuál es la probabilidad de sacar dos seises seguidos?',
      'Si un tren sale a 80 km/h y otro a 60 km/h en sentidos opuestos, ¿a qué distancia están después de 3 horas?',
      'Un coche recorre 150 km en 2 horas, ¿cuál es su velocidad promedio?',
    ];
    for (final p in reasoningPrompts) {
      test('razonamiento: "$p"', () {
        expect(IntentRouter.route(p).role, AgentRole.reasoning);
      });
    }

    final generalPrompts = [
      'Cuéntame sobre la historia de Roma',
      'Ayúdame a escribir un correo para pedir vacaciones',
      'Dame ideas para el cumpleaños de mi mamá',
      'Tengo 3 horas libres este fin de semana, ¿qué me recomiendas hacer?',
      'Mi casa está a 5 km de la playa y me encanta ir',
      'Explícame qué es la fotosíntesis con un ejemplo sencillo',
      'La final del torneo fue muy emocionante al final',
    ];
    for (final p in generalPrompts) {
      test('general: "$p"', () {
        final plan = IntentRouter.route(p);
        expect(plan.role, AgentRole.general);
      });
    }

    test('mensajes cortos y saludos usan el rol rápido', () {
      expect(IntentRouter.route('hola').role, AgentRole.quick);
      expect(IntentRouter.route('Gracias!').role, AgentRole.quick);
      expect(IntentRouter.route('buenos días kai').role, AgentRole.quick);
    });

    test('un mensaje corto de código no es "rápido"', () {
      expect(IntentRouter.route('fix this bug dart').role, AgentRole.code);
    });

    test('el rol elegido por el usuario manda sobre la detección', () {
      final plan = IntentRouter.route('hola', forcedRole: AgentRole.reasoning);
      expect(plan.role, AgentRole.reasoning);
      expect(plan.confidence, 1.0);
    });

    test('"final" y "programa" en español corriente no disparan código', () {
      expect(IntentRouter.route('Al final del día quiero descansar').role,
          isNot(AgentRole.code));
    });
  });

  group('IntentRouter - búsqueda en internet', () {
    test('orden explícita', () {
      for (final p in [
        'Busca en internet cuál es la capital de Mongolia',
        'puedes buscar en la web recetas de pozole',
        'búscame en google el horario del metro',
        'investiga en internet sobre baterías de estado sólido',
      ]) {
        final plan = IntentRouter.route(p);
        expect(plan.search, SearchIntent.explicit, reason: p);
      }
    });

    test('temas de actualidad activan la búsqueda automática', () {
      for (final p in [
        '¿Cuáles son las últimas noticias de tecnología?',
        '¿Qué clima hará mañana en Guadalajara?',
        'precio del dólar hoy',
        '¿Cuál es la última versión de Flutter?',
        '¿Quién es el actual presidente de Argentina?',
        '¿Quién ganó el partido de ayer? resultado del Barcelona',
      ]) {
        final plan = IntentRouter.route(p);
        expect(plan.search, isNot(SearchIntent.none), reason: p);
      }
    });

    test('conocimiento estable NO busca en internet', () {
      for (final p in [
        'Explícame qué es la fotosíntesis',
        'Escribe una función para invertir un texto',
        'Resuelve 25 * 4',
        'Hola, ¿cómo estás?',
        'Dame una receta de pasta',
      ]) {
        expect(IntentRouter.route(p).search, SearchIntent.none, reason: p);
      }
    });
  });

  group('IntentRouter - consulta de búsqueda', () {
    test('quita la orden y los saludos, conserva mayúsculas y tildes', () {
      expect(
          IntentRouter.buildSearchQuery(
              'Busca en internet cuál es la capital de Mongolia'),
          'cuál es la capital de Mongolia');
      expect(
          IntentRouter.buildSearchQuery(
              'Hola Vantablack Hub, ¿puedes buscar en la web recetas de pozole?'),
          'recetas de pozole');
      expect(
          IntentRouter.buildSearchQuery(
              '¿Cuáles son las últimas noticias de tecnología?'),
          'Cuáles son las últimas noticias de tecnología');
    });

    test('no envía el mensaje completo si es muy largo', () {
      final long = 'noticias ${'de tecnología ' * 40}';
      expect(
          IntentRouter.buildSearchQuery(long).length, lessThanOrEqualTo(150));
    });

    test('si no queda texto usa el original', () {
      expect(IntentRouter.buildSearchQuery('busca en internet'), isNotEmpty);
    });

    test('normalize conserva la longitud', () {
      const s = 'Qué ÁRBOL grande, ñandú';
      expect(IntentRouter.normalize(s).length, s.length);
      expect(IntentRouter.normalize(s), 'que arbol grande, nandu');
    });
  });
}
