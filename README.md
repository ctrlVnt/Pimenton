# 🍳 Pimenton

A modern **Flutter** application built with **Material 3** for managing, organizing, importing, and sharing your favorite food recipes. Organize recipes into custom cookbooks, import recipes directly from websites or social media links, discover suggested seasonal recipes, load existing `.json` and `.paprika` recipe files, and share your culinary collections effortlessly.

---

## 📱 Screenshots

| Home & Suggested Recipes | Recipe Book View | Recipe Detail | Settings & Dark Mode |
| :---: | :---: | :---: | :---: |
| ![Home & Suggested](assets/screenshots/Screenshot_1.png) | ![Recipe Book](assets/screenshots/Screenshot_2.png) | ![Recipe Detail](assets/screenshots/Screenshot_3.png) | ![Settings & Theme](assets/screenshots/Screenshot_4.png) |

---

## ✨ Features

- **📚 Multiple Recipe Books**: Create, customize, and manage distinct cookbooks (e.g., *Favorites*, *Italian*, *Desserts*).
- **🌱 No Waste Kitchen**: Find recipes across your cookbooks based on ingredients you have in your kitchen.
- **✨ Open Source Suggested & Seasonal Recipes**: Browse weekly specials and seasonal recipes fetched from open source sources, preview details, and save them directly to your cookbooks.
- **✍️ Manual Recipe Creation & Editing**: Build rich recipe entries with prep time, cook time, servings, step-by-step instructions, ingredients list, and custom hero images.
- **🌐 Web Page Import (In-App Browser)**: Navigate to any recipe website using an in-app WebView and extract recipes automatically using Schema.org `JSON-LD` parser.
- **🔗 Social Link Extraction**: Paste direct links from Instagram, TikTok, Facebook, or food blogs to automatically scrape title, image, and description meta-data.
- **🏠 Mealie Self-Hosted Integration**: Connect directly to your self-hosted **Mealie** server to import all recipes or individual recipes by slug/URL.
- **📁 File Import Support**: Import recipes from `.json` files (including Mealie JSON exports) or `.paprika` archives.
- **📤 Easy Sharing**: Export individual recipes or entire cookbooks as JSON files using the native system share dialog.
- **🎨 Material 3 UI & Dynamic Theming**: Clean, responsive layout with Material 3 components and customizable Theme Choice (Light, Dark, or System default) saved in Settings.

---

## 🚀 Getting Started

### Installation

1. **Clone the repository:**
   ```bash
   git clone https://github.com/your-username/pimenton.git
   cd pimenton
   ```

2. **Install dependencies:**
   ```bash
   flutter pub get
   ```

3. **Run the app:**
   ```bash
   # On Android / iOS / Desktop
   flutter run
   ```

---

## 📦 Supported File Formats & Sources for Import

| Format / Source | Extension / Source | Description |
| :--- | :--- | :--- |
| **Mealie Server** | API / URL | Direct connection to self-hosted Mealie instance |
| **JSON** | `.json` | Single recipe JSON, array of recipes, or Mealie JSON export |
| **Paprika Archive** | `.paprikarecipes` / `.zip` | Zip archive containing gzipped JSON files |

---


---

## Download

you can download the pre-release directly from GitHub: https://github.com/ctrlVnt/Pimenton/releases/tag/pre-release

---

## 📄 License

This project is open source and available under the [MIT License](LICENSE).
