import 'package:flutter/material.dart';

enum Guide {
  setup('Getting started', Icons.rocket_launch_outlined),
  login('Connect to UCloud', Icons.cloud_outlined),
  ssh('Set up SSH access', Icons.key_outlined),
  pair('Connect another device', Icons.devices_outlined),
  launch('Launch your first job', Icons.play_circle_outline),
  transfer('Transfer files between workspaces', Icons.drive_file_move_outline),
  connect('Connect to a running job', Icons.terminal),
  notifications('Set up notifications', Icons.notifications_outlined),
  alerts('Configure resource alerts', Icons.notification_add_outlined),
  apply('Apply for resources', Icons.note_add_outlined),
  renew('Renew an allocation', Icons.event_repeat),
  model('Configure Assistant', Icons.chat_bubble_outline),
  agent('Configure MCP access', Icons.hub_outlined),
  discover('Discover DFM UCloud', Icons.explore_outlined),
  dashboard('Dashboard and workspaces', Icons.dashboard_outlined),
  jobs('Jobs and job details', Icons.terminal),
  terminal('Embedded terminal and tmux', Icons.view_week_outlined),
  drives('Drives and file management', Icons.folder_open_outlined),
  project('Project and members', Icons.group_outlined),
  resources('Resources and allocations', Icons.pie_chart_outline),
  assistant('Assistant and MCP tools', Icons.chat_bubble_outline),
  access('Access and security', Icons.shield_outlined);

  const Guide(this.title, this.icon);
  final String title;
  final IconData icon;
  bool get tour => index >= discover.index;
}

class Lesson {
  const Lesson(this.target, this.title, this.body, {this.tap = false});
  final String target, title, body;
  final bool tap;
}

// Targets describe controls, never account data. Missing controls get a
// labelled illustration rather than an invented job or a live action.
const tours = <Guide, List<Lesson>>{
  Guide.discover: [
    Lesson(
      'Dashboard',
      'Across workspaces',
      'See running jobs, queues and allocation warnings together. Tap Dashboard or choose Next.',
      tap: true,
    ),
    Lesson(
      'Switch workspace',
      'Your workspace',
      'This selector changes the project for Jobs, Drives and Resources. Dashboard filters stay separate.',
    ),
    Lesson(
      'Jobs',
      'Run and reuse',
      'Choose Jobs to see active work. Past lets you review an earlier job and reuse its settings.',
      tap: true,
    ),
    Lesson(
      'Details',
      'Inside a job',
      'Details opens monitoring, SSH and Web connection choices. Available actions depend on the job.',
    ),
    Lesson(
      'Drives',
      'Find your files',
      'Browse folders, compare sizes and share files. Select Drives to continue.',
      tap: true,
    ),
    Lesson(
      'Project',
      'Your team',
      'Look up members and groups. Available tools depend on your project role.',
      tap: true,
    ),
    Lesson(
      'Resources',
      'Your budget',
      'Review your allocations and usage before starting work.',
      tap: true,
    ),
    Lesson(
      'Assistant',
      'Ask about your work',
      'Choose a model and decide which workspaces and actions to share. Nothing is sent by this tour.',
    ),
    Lesson(
      'Access',
      'Access and settings',
      'Manage devices and SSH keys in Access. Settings controls sign-in, notifications and appearance. Help & guides is here whenever you need it.',
    ),
  ],
  Guide.dashboard: [
    Lesson(
      'Filter by workspace',
      'Choose your view',
      'Narrow the dashboard without switching the workspace used by other pages.',
    ),
    Lesson(
      'Running',
      'Find active work',
      'Use Running or Queued to filter the list. A partial count means some workspaces could not be checked.',
    ),
    Lesson(
      'Mine',
      'Only your jobs',
      'Use Mine to hide other members’ jobs. Search also matches names, IDs, owners and applications.',
    ),
    Lesson(
      'Details',
      'Inspect a job',
      'Details opens the job in its own workspace. Back preserves your dashboard filters.',
    ),
    Lesson(
      'Start app',
      'Start in the right place',
      'Start app asks where to run your job. Review the workspace and cost before submitting.',
    ),
  ],
  Guide.jobs: [
    Lesson(
      'Switch workspace',
      'Scope your list',
      'Choose one workspace or combine active jobs across projects.',
    ),
    Lesson(
      'Filters & sort',
      'Find a run',
      'Filter by owner or date and change the order. Search narrows the current list.',
    ),
    Lesson(
      'Details',
      'Job details',
      'Open Details for the full job view. You can also take a tour from the job itself.',
    ),
    Lesson(
      'SSH',
      'Connect',
      'SSH and Web open connection options. Choose a client before connecting.',
    ),
    Lesson(
      'Adjust time',
      'Check the time',
      'Review the remaining time and any cost before changing the duration.',
    ),
    Lesson(
      'Past',
      'Rerun earlier work',
      'Select Past to find completed jobs and review their settings before cloning.',
      tap: true,
    ),
    Lesson(
      'Applications',
      'Choose an application',
      'Browse applications or choose Start app for the launch editor.',
      tap: true,
    ),
  ],
  Guide.terminal: [
    Lesson(
      'Browse existing tmux sessions',
      'Pick a session',
      'Choose an existing session or enter a name when connecting. A new name creates a separate session.',
    ),
    Lesson(
      'Private key',
      'Sign in securely',
      'Select a saved key. On a first connection verify the host fingerprint independently.',
    ),
    Lesson(
      'Reset zoom',
      'Read comfortably',
      'Pinch to zoom. Pan across a wide terminal and use the percentage control to reset.',
    ),
    Lesson(
      'tmux windows and panes',
      'Manage windows',
      'Use this menu to select windows and split panes. Standard tmux uses Ctrl+B as its default prefix.',
    ),
    Lesson(
      'New tmux window',
      'Work in parallel',
      'In tmux control mode the window strip switches windows. The plus button creates one.',
    ),
    Lesson(
      'Detach tmux',
      'Return later',
      'Detach to leave a tmux session running. Plain SSH disconnects instead. Neither stops the UCloud job.',
    ),
  ],
  Guide.drives: [
    Lesson(
      'Files',
      'Open a drive',
      'Choose a drive and browse folders. The app remembers your sorting per workspace.',
      tap: true,
    ),
    Lesson(
      'Sort',
      'Compare sizes',
      'Sort by size to compare files. Calculating full folder sizes can take time on large drives.',
    ),
    Lesson(
      'Favorites',
      'Keep shortcuts',
      'Mark frequently used folders or files as favorites to find them here.',
      tap: true,
    ),
    Lesson(
      'Shared',
      'Check access',
      'Review shared items and who can access them. Sharing requires a separate action.',
      tap: true,
    ),
    Lesson(
      'Synchronization',
      'Sync folders',
      'Review synchronization settings and status for supported providers.',
    ),
    Lesson(
      'Trash',
      'Recover files',
      'Inspect deleted items here. Check the drive before restoring or permanently deleting anything.',
      tap: true,
    ),
  ],
  Guide.project: [
    Lesson(
      'Members',
      'Your project',
      'Select a project in the workspace menu to see members. Roles determine which changes you can make.',
      tap: true,
    ),
    Lesson(
      'Groups',
      'Organize access',
      'Groups let you manage access for several people together.',
      tap: true,
    ),
    Lesson(
      'Subprojects',
      'Related projects',
      'Look here for workspaces below the selected project.',
      tap: true,
    ),
    Lesson(
      'Project settings',
      'Project details',
      'Review project settings. Some options are restricted to administrators.',
      tap: true,
    ),
    Lesson(
      'Switch workspace',
      'Change context',
      'Use the workspace selector to return to a different project.',
    ),
  ],
  Guide.resources: [
    Lesson(
      'Allocations',
      'Remaining resources',
      'Compare balances by provider. Unknown usage is different from zero remaining.',
      tap: true,
    ),
    Lesson(
      'Usage',
      'Follow consumption',
      'Review past consumption and compare time periods.',
      tap: true,
    ),
    Lesson(
      'AI',
      'AI allowances',
      'Look for available AI resources in this workspace before configuring a provider.',
      tap: true,
    ),
    Lesson(
      'Grant applications',
      'Applications',
      'Review requests and their status. Eligible users can start a new application or renewal.',
      tap: true,
    ),
    Lesson(
      'Products & pricing',
      'Estimate cost',
      'Check the provider and billing unit before choosing resources.',
      tap: true,
    ),
  ],
  Guide.assistant: [
    Lesson(
      'New chat',
      'Separate conversations',
      'Use a fresh chat for a new topic. Open Chats on a phone to return to earlier discussions.',
    ),
    Lesson(
      'Model settings',
      'Choose a model',
      'Use an on-device model or an OpenAI-compatible endpoint. Review where your messages will go.',
    ),
    Lesson(
      'Configure MCP access',
      'Decide what to share',
      'Select workspaces, allowed tools and confirmation rules. Chats share the active permissions.',
    ),
    Lesson(
      'Example prompts',
      'Try a question',
      'The lightbulb suggests questions. You can edit a prompt before sending.',
    ),
    Lesson(
      'Insert text file',
      'Add context',
      'Review an excerpt from your device or Drives before including it.',
    ),
    Lesson(
      'Send',
      'Inspect the work',
      'Expand tool calls to review results. Check the workspace carefully before confirming a change.',
    ),
  ],
  Guide.access: [
    Lesson(
      'SSH keys',
      'Keys and devices',
      'UCloud holds public keys. Private keys stay in secure storage on your device.',
      tap: true,
    ),
    Lesson(
      'On this device',
      'Check the match',
      'Compare fingerprints. Only the matching public key needs registration.',
    ),
    Lesson(
      'API tokens',
      'Workspace credentials',
      'Distinguish tokens issued by UCloud from credentials saved on this device.',
      tap: true,
    ),
    Lesson(
      'Connect devices',
      'Send or receive',
      'Pick a direction, then choose workspace access or an SSH key. Keep QR codes private.',
      tap: true,
    ),
    Lesson(
      'Agent access',
      'Control tools',
      'Limit workspaces and capabilities. Keep confirmation enabled for changes.',
      tap: true,
    ),
  ],
};
const jobDetailLessons = [
  Lesson(
    'Overview',
    'Job summary',
    'Review the job identity, resources, state and remaining time.',
  ),
  Lesson(
    'SSH',
    'Shell access',
    'Choose a terminal and decide whether to reuse a tmux session.',
  ),
  Lesson(
    'Web',
    'Web access',
    'Pick an interface and browser. Private links should stay private.',
  ),
  Lesson(
    'Telemetry',
    'Live measurements',
    'Inspect CPU, memory and GPU activity. Availability depends on the provider.',
  ),
  Lesson(
    'Output',
    'Inspect output',
    'Read logs and startup messages. They may contain private information.',
  ),
  Lesson(
    'Copy job link',
    'Return to this job',
    'Copy a link to this job. Other users still need access.',
  ),
];
