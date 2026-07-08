-- ============================================
-- service
-- ============================================
CREATE TABLE service (
    id                    VARCHAR(36) PRIMARY KEY,
    "name"                VARCHAR(255),
    "nameAr"              VARCHAR(255),
    description           TEXT,
    "servingTime"         INTEGER,
    "isDeleted"           BOOLEAN DEFAULT FALSE,
    "merchantID"          VARCHAR(36) REFERENCES merchant(id),
    "createdAt"           BIGINT,
    "updatedAt"           BIGINT,
    "embeddingVector"     VECTOR(384),
    "embeddingGeneratedAt" BIGINT,
    "embeddingModel"      VARCHAR(255)
);

-- ============================================
-- servicecategory
-- ============================================
CREATE TABLE servicecategory (
    id              VARCHAR(36) PRIMARY KEY,
    "name"          VARCHAR(255),
    "arName"        VARCHAR(255),
    "parentCategory" VARCHAR(36) DEFAULT '',
    "isActive"      BOOLEAN,
    "isDeleted"     BOOLEAN DEFAULT FALSE,
    "createdBy"     VARCHAR(36),
    "updatedBy"     VARCHAR(36),
    "deletedAt"     BIGINT,
    "merchantId"    VARCHAR(36) REFERENCES merchant(id),
    "createdAt"     BIGINT,
    "updatedAt"     BIGINT
);

-- ============================================
-- servicetrans
-- ============================================
CREATE TABLE servicetrans (
    id              VARCHAR(36) PRIMARY KEY,
    "serviceID"     VARCHAR(36) REFERENCES service(id),
    lang            VARCHAR(10) NOT NULL,
    "name"          VARCHAR(255),
    description     TEXT,
    "isDeleted"     BOOLEAN DEFAULT FALSE,
    "createdAt"     BIGINT,
    "updatedAt"     BIGINT
);

-- ============================================
-- branchservice
-- ============================================
CREATE TABLE branchservice (
    id              VARCHAR(36) PRIMARY KEY,
    "branchID"      VARCHAR(36) REFERENCES branch(id),
    "servicesID"    VARCHAR(36) REFERENCES service(id),
    "isActive"      BOOLEAN DEFAULT FALSE,
    "createdAt"     BIGINT,
    "updatedAt"     BIGINT
);