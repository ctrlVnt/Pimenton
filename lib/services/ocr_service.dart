import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../models/recipe.dart';

enum _OcrSection { header, ingredients, instructions }

class OcrService {
  /// Scans the image file at [imagePath] using ML Kit Text Recognition and returns the raw recognized text.
  static Future<String> recognizeTextFromImage(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

    try {
      final RecognizedText recognizedText = await textRecognizer.processImage(inputImage);
      return recognizedText.text;
    } catch (e) {
      rethrow;
    } finally {
      await textRecognizer.close();
    }
  }

  /// Parses raw OCR text into a structured [Recipe] object.
  static Recipe parseOcrTextToRecipe(String rawText, String bookId, {String? imagePath}) {
    final lines = rawText
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (lines.isEmpty) {
      return Recipe(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        bookId: bookId,
        title: 'Scanned Recipe',
        description: '',
        ingredients: [],
        instructions: [],
        imageUrl: imagePath ?? '',
      );
    }

    String title = lines.first;
    String description = '';
    List<String> ingredients = [];
    List<String> instructions = [];
    String prepTime = '';
    String cookTime = '';
    String servings = '';

    // Regex keywords for section headers (supporting English, French, Spanish, Italian, German)
    final ingredientHeaderRegex = RegExp(
      r'^(ingredients?|ingrédients?|ingredientes?|ingrediente|zutaten|what you need|shopping list)',
      caseSensitive: false,
    );

    final instructionHeaderRegex = RegExp(
      r'^(instructions?|directions?|preparation|préparation|préparations|preparación|preparazione|zubreitung|steps?|method|mode d.emploi|étapes?|procedure|procédure|how to make)',
      caseSensitive: false,
    );

    final prepTimeRegex = RegExp(r'(prep|préparation|preparación)\s*time?\s*:?\s*(\d+\s*(mins?|minutes?|hours?|h))', caseSensitive: false);
    final cookTimeRegex = RegExp(r'(cook|cuisson|cocción)\s*time?\s*:?\s*(\d+\s*(mins?|minutes?|hours?|h))', caseSensitive: false);
    final servingsRegex = RegExp(r'(servings?|portions?|serves|rendement)\s*:?\s*(\d+|\w+)', caseSensitive: false);

    _OcrSection currentSection = _OcrSection.header;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];

      // Extract prep/cook/servings if present
      final prepMatch = prepTimeRegex.firstMatch(line);
      if (prepMatch != null && prepTime.isEmpty) {
        prepTime = prepMatch.group(2) ?? '';
      }
      final cookMatch = cookTimeRegex.firstMatch(line);
      if (cookMatch != null && cookTime.isEmpty) {
        cookTime = cookMatch.group(2) ?? '';
      }
      final servingsMatch = servingsRegex.firstMatch(line);
      if (servingsMatch != null && servings.isEmpty) {
        servings = servingsMatch.group(2) ?? '';
      }

      // Check section headers
      if (ingredientHeaderRegex.hasMatch(line)) {
        currentSection = _OcrSection.ingredients;
        continue;
      }

      if (instructionHeaderRegex.hasMatch(line)) {
        currentSection = _OcrSection.instructions;
        continue;
      }

      // Process line according to current section
      if (currentSection == _OcrSection.header) {
        if (i == 0) {
          title = line;
        } else if (description.isEmpty && !prepTimeRegex.hasMatch(line) && !cookTimeRegex.hasMatch(line)) {
          description = line;
        }
      } else if (currentSection == _OcrSection.ingredients) {
        // Clean leading bullets or numbers from ingredients
        final cleanedIngredient = line.replaceAll(RegExp(r'^[\s\-*•\d+.)]+'), '').trim();
        if (cleanedIngredient.isNotEmpty) {
          ingredients.add(cleanedIngredient);
        }
      } else if (currentSection == _OcrSection.instructions) {
        // Clean leading step numbers if needed
        final cleanedStep = line.replaceAll(RegExp(r'^[\s\-*•\d+.)]+'), '').trim();
        if (cleanedStep.isNotEmpty) {
          instructions.add(cleanedStep);
        }
      }
    }

    // Fallback if no sections were detected: put lines after title into ingredients/instructions or raw
    if (ingredients.isEmpty && instructions.isEmpty && lines.length > 1) {
      final bodyLines = lines.sublist(1);
      // Split half into ingredients and half into instructions or put line-by-line
      ingredients = bodyLines.take((bodyLines.length / 2).ceil()).toList();
      instructions = bodyLines.skip((bodyLines.length / 2).ceil()).toList();
    }

    return Recipe(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      bookId: bookId,
      title: title,
      description: description,
      prepTime: prepTime,
      cookTime: cookTime,
      servings: servings,
      ingredients: ingredients,
      instructions: instructions,
      imageUrl: imagePath ?? '',
    );
  }
}
