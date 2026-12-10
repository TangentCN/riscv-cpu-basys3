'use strict';

const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');

const HDL_EXTENSIONS = new Set(['.v', '.vh', '.sv', '.svh', '.vhd', '.vhdl']);

function isUsableExtensionRoot(root) {
  try {
    const pkg = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));
    const documenter = path.join(root, 'out', 'colibri', 'documenter', 'documenter.js');
    const language = path.join(root, 'out', 'colibri', 'common', 'general.js');
    const outputType = path.join(root, 'out', 'colibri', 'documenter', 'common.js');
    return pkg.publisher === 'teros-technology'
      && pkg.name === 'teroshdl'
      && fs.existsSync(documenter)
      && fs.existsSync(language)
      && fs.existsSync(outputType);
  } catch {
    return false;
  }
}

function findTerosExtension() {
  const explicit = process.env.TEROSHDL_EXTENSION_PATH;
  if (explicit) {
    const resolved = path.resolve(explicit);
    if (!isUsableExtensionRoot(resolved)) {
      throw new Error(
        `TEROSHDL_EXTENSION_PATH does not point to a usable TerosHDL extension: ${resolved}\n`
        + 'Expected package.json, out/colibri JavaScript files, and the Verilog parser WASM file.'
      );
    }
    return resolved;
  }

  const home = os.homedir();
  const extensionDirs = [
    process.env.VSCODE_EXTENSIONS,
    path.join(home, '.vscode', 'extensions'),
    path.join(home, '.vscode-insiders', 'extensions'),
  ].filter(Boolean);

  const candidates = [];
  for (const extensionsDir of [...new Set(extensionDirs)]) {
    if (!fs.existsSync(extensionsDir)) continue;
    let entries;
    try {
      entries = fs.readdirSync(extensionsDir, { withFileTypes: true });
    } catch {
      continue;
    }

    for (const entry of entries) {
      if (!entry.isDirectory() || !entry.name.toLowerCase().startsWith('teros-technology.teroshdl-')) {
        continue;
      }
      const root = path.join(extensionsDir, entry.name);
      if (!isUsableExtensionRoot(root)) continue;
      let version = '0.0.0';
      try {
        version = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8')).version || version;
      } catch { /* use fallback */ }
      candidates.push({ root, version, mtime: fs.statSync(root).mtimeMs });
    }
  }

  if (candidates.length === 0) {
    throw new Error(
      'Could not find an installed TerosHDL extension with its Colibri backend.\n'
      + 'Install/enable TerosHDL in VS Code, or set TEROSHDL_EXTENSION_PATH to the extension folder.\n'
      + `Searched: ${extensionDirs.join('; ')}`
    );
  }
  const collator = new Intl.Collator(undefined, { numeric: true, sensitivity: 'base' });
  candidates.sort((a, b) => collator.compare(b.version, a.version) || b.mtime - a.mtime);
  return candidates[0].root;
}

function getLanguage(extensionRoot, inputPath) {
  const { LANGUAGE } = require(path.join(extensionRoot, 'out', 'colibri', 'common', 'general.js'));
  const ext = path.extname(inputPath).toLowerCase();
  if (ext === '.vhd' || ext === '.vhdl') return LANGUAGE.VHDL;
  if (ext === '.sv' || ext === '.svh') return LANGUAGE.SYSTEMVERILOG;
  if (ext === '.v' || ext === '.vh') return LANGUAGE.VERILOG;
  throw new Error(`Unsupported HDL extension: ${ext || '(none)'}`);
}

function printUsage() {
  console.log([
    'Generate an HDL module-symbol SVG using the installed TerosHDL backend.',
    '',
    'Usage:',
    '  node teros-module-diagram.cjs <input HDL file> <output SVG file>',
    '  node teros-module-diagram.cjs --out-dir <output directory> <input HDL file>',
    '',
    'Examples:',
    '  node teros-module-diagram.cjs .\\src\\top.sv .\\build\\symbols\\top.svg',
    '  node teros-module-diagram.cjs --out-dir .\\build\\symbols .\\src\\top.sv',
    '',
    'In --out-dir mode, the output file is named <source>-<module>.svg.',
    '',
    'Optional environment variable:',
    '  TEROSHDL_EXTENSION_PATH  Explicit path to the installed TerosHDL extension folder.',
  ].join('\n'));
}

async function main() {
  const args = process.argv.slice(2);
  if (args.length === 0 || args.includes('--help') || args.includes('-h')) {
    printUsage();
    process.exitCode = args.length === 0 ? 2 : 0;
    return;
  }
  let inputArgument;
  let requestedOutputPath = null;
  let requestedOutputDir = null;

  if (args[0] === '--out-dir') {
    if (args.length !== 3) {
      printUsage();
      throw new Error('Expected: --out-dir <output directory> <input HDL file>.');
    }
    requestedOutputDir = path.resolve(args[1]);
    inputArgument = args[2];
  } else {
    if (args.length !== 2) {
      printUsage();
      throw new Error('Expected <input HDL file> <output SVG file>.');
    }
    inputArgument = args[0];
    requestedOutputPath = path.resolve(args[1]);
  }

  const inputPath = path.resolve(inputArgument);
  if (!fs.existsSync(inputPath) || !fs.statSync(inputPath).isFile()) {
    throw new Error(`Input HDL file not found: ${inputPath}`);
  }
  if (!HDL_EXTENSIONS.has(path.extname(inputPath).toLowerCase())) {
    throw new Error(`Unsupported HDL file extension: ${path.extname(inputPath)}`);
  }

  const extensionRoot = findTerosExtension();
  const { Documenter } = require(path.join(extensionRoot, 'out', 'colibri', 'documenter', 'documenter.js'));
  const language = getLanguage(extensionRoot, inputPath);
  const code = fs.readFileSync(inputPath, 'utf8');
  const config = {
    verilog_symbol: '//',
    vhdl_symbol: '--',
    enable_fsm: false,
  };

  const documenter = new Documenter();
  const hdlElement = await documenter.get_code_tree(code, language, config);
  if (!hdlElement || typeof documenter.get_diagram_svg_from_code_tree !== 'function') {
    throw new Error('The installed TerosHDL backend API does not match this wrapper.');
  }
  if (!hdlElement.name) {
    throw new Error(
      'TerosHDL did not recognize a module/entity in this file. Check the HDL syntax and parser assets in the installed extension.'
    );
  }

  const svg = documenter.get_diagram_svg_from_code_tree(hdlElement);
  if (typeof svg !== 'string' || !svg.includes('<svg') || !svg.trim()) {
    throw new Error(
      'TerosHDL did not produce an SVG diagram. Check that the file contains a supported module/entity '
      + 'with ports or generics, and that the installed extension includes its parser WASM files.'
    );
  }
  const outputPath = requestedOutputDir
    ? path.join(
        requestedOutputDir,
        `${path.basename(inputPath, path.extname(inputPath))}-${hdlElement.name}.svg`
      )
    : requestedOutputPath;

  fs.mkdirSync(path.dirname(outputPath), { recursive: true });
  fs.writeFileSync(outputPath, svg, 'utf8');
  const extensionVersion = JSON.parse(fs.readFileSync(path.join(extensionRoot, 'package.json'), 'utf8')).version;
  console.log(`TerosHDL ${extensionVersion}: ${inputPath} -> ${outputPath}`);
}

main().catch((error) => {
  console.error(`teros-module-diagram: ${error.message}`);
  if (process.env.TEROSHDL_DIAGRAM_DEBUG === '1') console.error(error.stack);
  process.exitCode = 1;
});
