// Local, synthetic user and request double for the isolated comparison.
const empty = () => ({
  items: [],
  itemsPerPage: 100,
  gifts: [],
  avatars: {},
  responses: [],
  models: [],
  benchmarks: [],
  categories: [],
  threads: [],
  stars: [],
  applicationNames: [],
  applications: [],
  carrousel: [],
  topPicks: [],
  newApplications: [],
  recentlyUpdated: [],
  availableProviders: [],
  providers: [],
  productsByProvider: {},
  groups: [],
  units: [],
  projects: [],
  wallets: [],
  periods: [],
  charts: [],
  data: [],
  availableUnits: [],
  allocations: [],
  features: {},
  responsesById: {},
});

function responseFor(p, params) {
  if (
    p.endsWith("/jobs/interactiveSession") &&
    location.pathname === "/app/applications/shell/23/0"
  ) {
    window.shellRequest = params.payload ?? params.body;
    return {
      responses: [
        {
          providerDomain: location.origin,
          providerId: "fixture",
          session: { type: "shell", sessionIdentifier: "synthetic" },
        },
      ],
    };
  }
  const r = empty();
  if (p.endsWith("inference/openPlayground"))
    return {
      connectTo: "wss://fixture.invalid/inference/playground",
      sessionToken: "fixture",
    };
  function currentWallet() {
    const wallet = structuredClone(fixtureWallet);
    Object.assign(wallet.allocationGroups[0].group.allocations[0], {
      startDate: Date.now() - 86400000,
      endDate: Date.now() + 3 * 86400000,
    });
    return wallet;
  }
  if (location.pathname.startsWith("/app/jobs")) {
    const wallet = currentWallet();
    wallet.paysFor.provider = "fixture";
    const product = {
      name: "ReviewGPU",
      productType: "COMPUTE",
      category: wallet.paysFor,
      description: "Fixture accelerator",
      cpu: 8,
      gpu: 1,
      memoryInGigs: 32,
      price: 1,
      balance: wallet.activeQuota,
      maxUsableBalance: wallet.maxUsable,
    };
    const address = {
      name: "address",
      productType: "NETWORK_IP",
      description: "Fixture IP",
      price: 1500000,
      category: {
        ...wallet.paysFor,
        name: "ip",
        productType: "NETWORK_IP",
        accountingFrequency: "PERIODIC_DAY",
        accountingUnit: {
          name: "Credit",
          namePlural: "Credits",
          displayFrequencySuffix: false,
          floatingPoint: true,
        },
      },
    };
    if (window.ipCapacity) {
      address.price = 1;
      Object.assign(address.category, {
        name: "address",
        accountingFrequency: "ONCE",
        accountingModel: "CAPACITY",
        accountingUnit: {
          name: "IP",
          namePlural: "IPs",
          floatingPoint: false,
          displayFrequencySuffix: false,
        },
      });
    }
    if (p.endsWith("networkips/retrieveProducts"))
      r.productsByProvider.fixture = [
        { product: address, support: { firewall: { enabled: true } } },
      ];
    if (
      p.endsWith("products/v2/browse") &&
      params.path.includes("filterProductType=NETWORK_IP")
    )
      return { ...r, items: [address] };
    if (p.endsWith("/networkips/firewall")) {
      (window.ruleChanges ??= []).push(params.body);
      return {};
    }
    if (p.endsWith("/networkips")) {
      (window.addresses ??= []).push(params.body);
      return { responses: [{ id: "71" }] };
    }
    if (p.endsWith("accounting/v2/browseWallets")) r.items = [wallet];
    if (p.endsWith("products/v2/browse")) r.items = [product];
    if (p.endsWith("jobs/retrieveProducts"))
      r.productsByProvider.fixture = [
        {
          product,
          support: {
            docker: { enabled: true },
            native: { enabled: false },
            virtualMachine: { enabled: false },
          },
        },
      ];
  }
  if (p.endsWith("features/retrieveToggles")) return [];
  if (p.endsWith("/auth/sessions"))
    return {
      items: [
        {
          userAgent: "Fixture tablet",
          ipAddress: "192.0.2.1",
          createdAt: 100000,
        },
      ],
      itemsPerPage: 10,
      page: 0,
      total: 1,
    };
  if (
    p.endsWith("/accounting/v2/browseWallets") &&
    location.pathname.includes("allocations")
  ) {
    r.items = [currentWallet()];
  }
  if (p.endsWith("/jobs/requestDynamicParameters"))
    return { parametersByProvider: {} };
  if (p.endsWith("/jobs")) {
    window.attemptedSubmission = true;
    throw Error("The comparison stops at the job editor");
  }
  if (p.endsWith("features/retrieveEnabled"))
    return location.search.includes("allocationV2")
      ? ["allocations-v2"]
      : location.search.includes("usageV2")
      ? ["usage-v2"]
      : [];
  if (p.endsWith("usage/retrieveOverview") || p.endsWith("usage/detail"))
    return usage(p.endsWith("/detail"));
  const now = Date.now();
  const item = (id, title) => ({
    id,
    createdAt: now,
    owner: { createdBy: "alex" },
    permissions: { myself: ["READ", "EDIT"] },
    specification: {
      title,
      product: { provider: "fixture", category: "c", id: "s" },
    },
    updates: [],
    status: {},
  });
  if (p.endsWith("networkips/retrieve") || p.endsWith("networkips/browse")) {
    const ip = {
      ...item("71", "Fixture IP"),
      specification: {
        product: {
          id: "address",
          category: window.ipCapacity ? "address" : "ip",
          provider: "fixture",
        },
        firewall: window.ruleChanges?.at(-1)?.items?.[0]?.firewall ?? {
          openPorts: [],
        },
      },
      status: { state: "READY", boundTo: [], ipAddress: "192.0.2.1" },
    };
    if (p.endsWith("networkips/retrieve")) return ip;
    if (window.addresses?.length) r.items = [ip];
    return r;
  }
  if (p.endsWith("usage/retrieve"))
    return {
      reports: [],
      categories: [],
      allocGroups: [],
      charts: [],
      usagePerUser: { data: [] },
    };
  if (
    p.endsWith("/jobs/browse") ||
    p.endsWith("/jobs/retrieve") ||
    p.endsWith("findGroupByApplication")
  ) {
    const j = item("23", "Training");
    Object.assign(j.specification, {
      name: "Training",
      product: { provider: "fixture", category: "GPU", id: "ReviewGPU" },
      application: { name: "ubuntu", version: "1" },
      replicas: 1,
      resources: [{ type: "file", path: "/32/Large", readOnly: true }],
      parameters: {},
      timeAllocation: { hours: 1, minutes: 0, seconds: 0 },
    });
    j.status = {
      state: "FAILURE",
      jobParametersJson: { siteVersion: 3, request: j.specification },
      resolvedApplication: {
        metadata: { name: "ubuntu", version: "1", title: "Ubuntu" },
        invocation: {
          tool: {
            tool: {
              description: {
                backend: "DOCKER",
                supportedProviders: ["fixture"],
              },
            },
          },
          parameters: [],
          applicationType: "BATCH",
          allowAdditionalMounts: true,
          allowPublicIp: true,
        },
      },
    };
    if (window.scopedJobs && p.endsWith("/jobs/browse")) {
      const project = params.projectOverride || "personal";
      window.scopedJobs.push(project);
      j.id = "51";
      if (project !== "personal") j.owner.project = project;
      if (project !== "compute") {
        j.specification.name = "Other run";
        j.status.state = "SUCCESS";
      }
    }
    if (p.endsWith("/jobs/retrieve")) return j;
    if (p.endsWith("findGroupByApplication"))
      return {
        specification: { title: "Ubuntu" },
        status: { applications: [j.status.resolvedApplication] },
      };
    r.items = [j];
  }
  if (p.endsWith("files/transfer")) {
    (window.folderTransfers ??= []).push(params.body);
    return {};
  }
  if (
    (location.pathname.startsWith("/app/jobs") ||
      location.pathname === "/app/files") &&
    p.includes("files/")
  ) {
    if (p.endsWith("files/browse"))
      (window.fileQueries ??= []).push([
        new URL(params.path, location.origin).searchParams.get("path"),
        params.projectOverride,
      ]);
    if (
      params.projectOverride === "storage" ||
      /[%/]2F34|[?&]id=34(?:&|$)/.test(params.path)
    ) {
      const storage = item("34", "Shared data");
      storage.owner.project = "storage";
      if (location.pathname === "/app/files")
        storage.specification.product.provider = "second-provider";
      if (p.endsWith("files/collections/retrieve")) return storage;
      if (p.endsWith("files/collections/browse"))
        return {
          ...r,
          items: params.path.includes("filterMemberFiles=SHOW_ONLY")
            ? []
            : [storage],
        };
      const folder = {
        ...storage,
        id: "/34/Results",
        status: { type: "DIRECTORY", modifiedAt: now },
      };
      if (p.endsWith("files/browse")) return { ...r, items: [folder] };
      if (p.endsWith("files/retrieve")) return folder;
    }
  }
  if (p.endsWith("files/collections/retrieve")) return item("32", "Corpus");
  if (p.endsWith("files/retrieve"))
    return {
      ...item("/32", "Corpus"),
      status: { type: "DIRECTORY", modifiedAt: now },
    };
  if (p.endsWith("files/collections/browse")) r.items = [item("32", "Corpus")];
  if (p.endsWith("files/browse") && location.pathname === "/app/files") {
    const query = new URL(params.path, location.origin).searchParams;
    const directory = query.get("path") || params.payload?.path || "/32";
    const dir = (name, total) => ({
      ...item(directory + "/" + name, name),
      status: {
        type: "DIRECTORY",
        sizeInBytes: 4096,
        sizeIncludingChildrenInBytes: total,
        modifiedAt: now,
      },
    });
    const file = (name, bytes) => ({
      ...item(directory + "/" + name, name),
      status: { type: "FILE", sizeInBytes: bytes, modifiedAt: now },
    });
    window.folderRequests ??= [];
    window.folderRequests.push(directory);
    if (directory === "/32")
      r.items = [
        dir("empty", 0),
        dir("big", 2048),
        dir("archive"),
        file("small", 500),
        dir("denied"),
      ];
    if (directory === "/32/archive") {
      if (query.get("next")) r.items = [dir("nested")];
      else {
        r.items = [dir("known", 1024), file(".a-hidden", 512)];
        r.next = "more";
      }
    }
    if (directory === "/32/archive/nested") r.items = [file("a", 1536)];
    if (directory === "/32/denied") throw { status: 403 };
    return r;
  }
  if (p.endsWith("files/browse"))
    r.items = ["Large", "Small"].map((name, i) => ({
      ...item("/32/" + name, name),
      status: {
        type: "DIRECTORY",
        sizeIncludingChildrenInBytes: i ? 12 : 512,
        modifiedAt: now,
      },
    }));
  if (p.endsWith("/grants/v2/submitRevision")) {
    window.attemptedGrantSubmission = true;
    throw Error("The comparison stops at the application draft");
  }
  if (p.endsWith("/grants/v2/retrieveGrantGivers")) {
    if (!location.search.includes("projectId=nlp")) return { grantGivers: [] };
    const gpu = fixtureWallet.paysFor;
    const categories = [
      {
        ...gpu,
        name: "Core",
        accountingUnit: {
          ...gpu.accountingUnit,
          name: "Core",
          namePlural: "Cores",
        },
      },
      gpu,
    ];
    return {
      grantGivers: ["other", "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"].map(
        (id, i) => ({
          id,
          title: i ? "Research fund" : "Another fund",
          description: i ? "Compute projects" : "Another fund",
          categories,
          templates: {
            structured: {
              revisionNumber: 7,
              personalProject: [],
              newProject: [],
              existingProject: [
                { title: "Progress", maxLength: 1000 },
                { title: "Plans" },
              ],
            },
          },
        })
      ),
    };
  }
  if (p.endsWith("/grants/v2/browse") || p.endsWith("/grants/v2/retrieve")) {
    r.items = [
      {
        id: "17",
        createdAt: now,
        updatedAt: now,
        createdBy: "alex",
        status: {
          overallState: "APPROVED",
          stateBreakdown: [],
          projectPI: "alex",
          hasUnreadComments: true,
          applicationHistory: [],
          comments: [
            {
              id: "71",
              username: "alex",
              createdAt: now,
              comment: "Fixture comment",
            },
            {
              id: "70",
              username: "another",
              createdAt: now - 50,
              comment: "Another message",
            },
          ],
          revisions: [],
        },
        currentRevision: {
          createdAt: now,
          updatedBy: "alex",
          revisionNumber: 1,
          document: {
            recipient: { type: "personalWorkspace", username: "alex" },
            allocationRequests: [],
            allocationPeriod: { start: now - 600000, end: now + 86400000 },
            form: {
              type: "structured",
              text: "Training",
              answerForms: [],
              subAllocator: false,
            },
          },
        },
      },
    ];
    r.items[0].status.revisions = [r.items[0].currentRevision];
    if (p.endsWith("/grants/v2/retrieve")) return r.items[0];
  }
  if (p.endsWith("inference/retrieveModels"))
    r.models = ["Fixture model", "Comparison model"].map((name) => ({
      name,
      chatSettings: { maxCompletionTokens: 1024 },
      reasoningEfforts: [],
      defaultReasoningEffort: "",
      pricePerAudioMinute: 0,
      pricePerMegaPixel: 0,
      endpoint: { basePath: "https://fixture.invalid", backendModelName: name },
      providerId: "fixture",
      title: name,
      capabilities: ["TextGeneration"],
      contextWindow: 8192,
      description: "Sample",
      page: { benchmarkScores: { qa: name == "Fixture model" ? "0%" : "87%" } },
      pricePerMillion: {
        input: 120,
        output: 150,
        ...(name == "Fixture model" ? {} : { cachedInput: 0 }),
      },
    }));
  r.benchmarks = [
    {
      id: "qa",
      higherIsBetter: true,
      modelNames: ["Fixture model", "Comparison model"],
      title: "Grounded answers",
      description: "Correct replies in a synthetic corpus.",
    },
  ];
  return r;
}
const fixture = {
  sub: "alex",
  firstNames: "Alex",
  lastName: "Example",
  principalType: "wayf",
  role: "USER",
  serviceLicenseAgreement: true,
};
function reply(params) {
  const path = params.path.split("?")[0];

  let response = responseFor(path, params);
  if (path.includes("projects/v2/browse"))
    response.items = [
      "compute",
      "storage",
      ...Array.from({ length: 15 }, (_, i) => "lab" + (i + 1)),
    ].map((id) => ({
      id,
      specification: { title: "Project " + id, canConsumeResources: true },
      status: { myRole: "USER", archived: false },
    }));
  if (
    path.includes("projects/v2/browse") &&
    location.search.includes("projectId=nlp")
  )
    response.items.push({
      id: "nlp",
      specification: { title: "Orchard", canConsumeResources: true },
      status: { myRole: "PI", archived: false },
    });
  return { request: { status: 200, getResponseHeader: () => null }, response };
}
export const Client = {
  userInfo: fixture,
  userRole: "USER",
  username: "alex",
  activeUsername: "alex",
  isLoggedIn: true,
  hasActiveProject: false,
  context: location.origin,
  apiContext: "/api",
  computeURL: (base, path) => location.origin + base + path,
  initializeStore() {},
  waitForCloudReady: async () => {},
  call: async (p) => reply(p),
  get: async (path) => reply({ path }),
};
export const WSFactory = {
  open: (_, options) => {
    const shell = location.pathname === "/app/applications/shell/23/0";
    const conn = {
      close() {},
      subscribe({ payload, handler }) {
        if (shell && payload?.type === "initialize") {
          window.shellInput = [];
          handler({
            type: "message",
            payload: { type: "data", data: "Fixture shell\r\n" },
          });
        }
        return { unsubscribe() {} };
      },
      call({ payload }) {
        if (shell && payload.type === "input")
          window.shellInput.push(payload.data);
      },
    };
    if (shell) queueMicrotask(() => options.init(conn));
    return conn;
  },
};

function usage(detail) {
  const validUntil = Date.now(),
    validFrom = validUntil - 7 * 86400000;
  const unit = {
    name: "GPU",
    namePlural: "GPUs",
    floatingPoint: false,
    displayFrequencySuffix: true,
  };
  const category = {
    name: "GPU",
    provider: "alpha",
    productType: "COMPUTE",
    accountingFrequency: "PERIODIC_MINUTE",
    accountingUnit: unit,
    accountingModel: "CONSUMPTION",
    freeToUse: false,
  };
  const nextQuotaDrop = {
    timestamp: validUntil + 3 * 86400000,
    quotaBefore: 1500000,
    quotaAfter: 0,
    wouldExceed: true,
  };
  const shared = {
    title: "Compute report",
    productType: "COMPUTE",
    accountingModel: "CONSUMPTION",
    unitAndFrequency: { unit, frequency: "PERIODIC_MINUTE" },
  };
  const data = {
    periodUsage: 120,
    activeQuota: 1500000,
    activeUsage: 700,
    quota: 1500000,
    totalUsage: 700,
    retiredUsage: 0,
    sparkline: [],
    nextQuotaDrop,
    nextMeaningfulExpiration: nextQuotaDrop.timestamp,
  };
  if (!detail)
    return {
      hasData: true,
      unitGroups: [
        { key: "gpu", ...shared, ...data, products: [{ category, ...data }] },
      ],
    };
  return {
    hasData: true,
    ...shared,
    validFrom,
    validUntil,
    unitGroupKey: "gpu",
    productsCovered: [category],
    bucketDurationMs: 86400000,
    kpis: {
      periodUsage: 120,
      periodLocalUsage: 120,
      periodChildrenUsage: 0,
      activeQuotaAtEnd: 1500000,
      activeUsageAtEnd: 700,
      totalUsageAtEnd: 700,
      retiredUsageAtEnd: 0,
      quotaAtEnd: 1500000,
      localUsageAtEnd: 700,
      maxUsableAtEnd: 1499300,
      activeAllocatedAtEnd: 0,
      totalAllocatedAtEnd: 0,
      avgUsage: 17,
      upstreamCapped: false,
      nextMeaningfulExpiration: nextQuotaDrop.timestamp,
      nextQuotaDrop,
    },
    children: [],
    timeline: [],
    events: [],
    dailyActivity: [{ timestamp: validFrom, usageChange: 0 }],
  };
}
