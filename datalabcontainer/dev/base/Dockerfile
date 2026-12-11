ARG APICURIO_CONVERTER_VERSION=3.0.8
ARG DEBEZIUM_VERSION=3.4.0.Final
ARG OPENLINEAGE_VERSION=1.38.0
ARG MARQUEZ_VERSION=0.50.0
ARG PROMETHEUS_VERSION=v3.2.1
ARG GRAFANA_VERSION=11.5.2

FROM maven:3.9.9-eclipse-temurin-17 AS apicurio-converter-builder
ARG APICURIO_CONVERTER_VERSION
WORKDIR /tmp/apicurio-converter
RUN cat <<EOF > pom.xml
<project xmlns="http://maven.apache.org/POM/4.0.0" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:schemaLocation="http://maven.apache.org/POM/4.0.0 https://maven.apache.org/xsd/maven-4.0.0.xsd">
  <modelVersion>4.0.0</modelVersion>
  <groupId>local.datalab</groupId>
  <artifactId>apicurio-converter-bundle</artifactId>
  <version>1.0.0</version>
  <dependencies>
    <dependency>
      <groupId>io.apicurio</groupId>
      <artifactId>apicurio-registry-utils-converter</artifactId>
      <version>${APICURIO_CONVERTER_VERSION}</version>
    </dependency>
  </dependencies>
</project>
EOF
RUN mvn -q -f pom.xml dependency:copy-dependencies -DincludeScope=runtime -DoutputDirectory=/tmp/apicurio-converter/libs

FROM maven:3.9.9-eclipse-temurin-17 AS openlineage-spark-builder
ARG OPENLINEAGE_VERSION
WORKDIR /tmp/openlineage-spark
RUN cat <<EOF > pom.xml
<project xmlns="http://maven.apache.org/POM/4.0.0" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:schemaLocation="http://maven.apache.org/POM/4.0.0 https://maven.apache.org/xsd/maven-4.0.0.xsd">
  <modelVersion>4.0.0</modelVersion>
  <groupId>local.datalab</groupId>
  <artifactId>openlineage-spark-bundle</artifactId>
  <version>1.0.0</version>
  <dependencies>
    <dependency>
      <groupId>io.openlineage</groupId>
      <artifactId>openlineage-spark_2.12</artifactId>
      <version>${OPENLINEAGE_VERSION}</version>
    </dependency>
  </dependencies>
</project>
EOF
RUN mvn -q -f pom.xml dependency:copy-dependencies -DincludeScope=runtime -DoutputDirectory=/tmp/openlineage-spark/libs

FROM quay.io/debezium/connect:${DEBEZIUM_VERSION} AS debezium-connect
FROM marquezproject/marquez:${MARQUEZ_VERSION} AS marquez-api
FROM marquezproject/marquez-web:${MARQUEZ_VERSION} AS marquez-web
FROM prom/prometheus:${PROMETHEUS_VERSION} AS prometheus-bin
FROM grafana/grafana:${GRAFANA_VERSION} AS grafana-bin

FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1

ARG AIRFLOW_VERSION=2.9.3
ARG AIRFLOW_PYTHON_MAJOR_MINOR=3.10

# Base tools
RUN apt-get update && apt-get install -y --no-install-recommends \
    python3 python3-pip python3-venv python3-dev pipx \
    openjdk-11-jdk openjdk-17-jre-headless \
    libsnappy1v5 libzstd1 libsasl2-2 libkrb5-dev \
    curl wget git ca-certificates \
    unixodbc unixodbc-dev \
    nodejs npm \
    build-essential \
    php-cli php-pgsql \
    scala \
    nano vim less \
    net-tools iputils-ping \
    procps \
    postgresql postgresql-client \
    redis-server \
    unzip \
    && rm -rf /var/lib/apt/lists/*

RUN ln -sf /usr/bin/python3 /usr/bin/python \
    && ln -sf /usr/bin/pip3 /usr/bin/pip \
    && cat <<'EOF' >/usr/local/bin/py
#!/usr/bin/env bash
exec python "$@"
EOF
RUN chmod +x /usr/local/bin/py

ENV JAVA11_HOME=/usr/lib/jvm/java-11-openjdk-amd64 \
    JAVA17_HOME=/usr/lib/jvm/java-17-openjdk-amd64 \
    JAVA_HOME=/usr/lib/jvm/java-11-openjdk-amd64 \
    PATH="$PATH:/usr/lib/jvm/java-11-openjdk-amd64/bin"

# Spark
ENV SPARK_VERSION=3.5.1 \
    HADOOP_SHORT=3 \
    SPARK_HOME=/opt/spark

ARG SPARK_TGZ_SHA512=3d8e3f082c602027d540771e9eba9987f8ea955e978afc29e1349eb6e3f9fe32543e3d3de52dff048ebbd789730454c96447c86ff5b60a98d72620a0f082b355
ADD https://archive.apache.org/dist/spark/spark-${SPARK_VERSION}/spark-${SPARK_VERSION}-bin-hadoop${HADOOP_SHORT}.tgz /tmp/spark.tgz
RUN echo "${SPARK_TGZ_SHA512}  /tmp/spark.tgz" | sha512sum -c - \
    && tar -xzf /tmp/spark.tgz -C /opt \
    && mv /opt/spark-${SPARK_VERSION}-bin-hadoop${HADOOP_SHORT} ${SPARK_HOME} \
    && rm /tmp/spark.tgz

COPY datalabcontainer/dev/spark/conf/ /tmp/spark-conf/
RUN cp /tmp/spark-conf/* ${SPARK_HOME}/conf/ \
    && rm -rf /tmp/spark-conf

# Hadoop
ENV HADOOP_VERSION_FULL=3.3.6 \
    HADOOP_HOME=/opt/hadoop

ARG HADOOP_TGZ_SHA512=de3eaca2e0517e4b569a88b63c89fae19cb8ac6c01ff990f1ff8f0cc0f3128c8e8a23db01577ca562a0e0bb1b4a3889f8c74384e609cd55e537aada3dcaa9f8a
ADD https://archive.apache.org/dist/hadoop/common/hadoop-${HADOOP_VERSION_FULL}/hadoop-${HADOOP_VERSION_FULL}.tar.gz /tmp/hadoop.tgz
RUN echo "${HADOOP_TGZ_SHA512}  /tmp/hadoop.tgz" | sha512sum -c - \
    && tar -xzf /tmp/hadoop.tgz -C /opt \
    && mv /opt/hadoop-${HADOOP_VERSION_FULL} ${HADOOP_HOME} \
    && rm /tmp/hadoop.tgz

# Hive (Spark 3.5.x compatibility)
ENV HIVE_VERSION=2.3.9 \
    HIVE_HOME=/opt/hive

ARG HIVE_TGZ_SHA256=1996327c96672e7ea8eaa8fc63972c75bc095287a32612e545e0e51c1622cb5c
# Use the Apache archive to avoid 404s when the mirror rotates
ADD https://archive.apache.org/dist/hive/hive-${HIVE_VERSION}/apache-hive-${HIVE_VERSION}-bin.tar.gz /tmp/hive.tgz
RUN echo "${HIVE_TGZ_SHA256}  /tmp/hive.tgz" | sha256sum -c - \
    && tar -xzf /tmp/hive.tgz -C /opt \
    && mv /opt/apache-hive-${HIVE_VERSION}-bin ${HIVE_HOME} \
    && rm /tmp/hive.tgz

COPY datalabcontainer/dev/lakehouses/hive/conf/ /tmp/hive-conf/
RUN cp /tmp/hive-conf/* ${HIVE_HOME}/conf/ \
    && rm -rf /tmp/hive-conf

# Trino (embedded in the same Data Lab container)
ENV TRINO_VERSION=435 \
    TRINO_HOME=/opt/trino

# The historical Maven archive redirects to a removed GitHub release asset.
# Keep the same Trino version using its official container distribution.
COPY --from=trinodb/trino:435 /usr/lib/trino/ /opt/trino/
RUN mkdir -p /opt/trino/etc-template

COPY datalabcontainer/dev/lakehouses/trino/etc/ /opt/trino/etc-template/

ENV APICURIO_REGISTRY_VERSION=3.2.0 \
    APICURIO_REGISTRY_HOME=/opt/apicurio-registry

COPY --from=apicurio/apicurio-registry:3.2.0 /deployments "${APICURIO_REGISTRY_HOME}"
COPY --from=eclipse-temurin:21-jre-jammy /opt/java/openjdk /opt/java/openjdk-21

ENV MARQUEZ_HOME=/opt/marquez \
    MARQUEZ_WEB_HOME=/opt/marquez-web \
    PROMETHEUS_HOME=/opt/prometheus \
    GRAFANA_HOME=/opt/grafana \
    OPENLINEAGE_SPARK_HOME=/opt/openlineage-spark

COPY --from=marquez-api /usr/src/app/ "${MARQUEZ_HOME}/"
COPY --from=marquez-web /usr/src/app/ "${MARQUEZ_WEB_HOME}/"
COPY --from=prometheus-bin /bin/prometheus "${PROMETHEUS_HOME}/prometheus"
COPY --from=prometheus-bin /bin/promtool "${PROMETHEUS_HOME}/promtool"
COPY --from=grafana-bin /usr/share/grafana/ "${GRAFANA_HOME}/"
COPY --from=openlineage-spark-builder /tmp/openlineage-spark/libs/ "${OPENLINEAGE_SPARK_HOME}/lib/"

ENV KAFKA_VERSION=3.7.1 \
    KAFKA_SCALA_VERSION=2.13 \
    KAFKA_HOME=/opt/kafka

ARG KAFKA_TGZ_SHA512=78e985235d245ba9e2951a82e723a62b8aba8b74a2c8376f7271906af715a36de9142c446096f13fd4bff3a4c10f1d080eb924e91e2256ec2db779906fd6737d
ADD https://archive.apache.org/dist/kafka/${KAFKA_VERSION}/kafka_${KAFKA_SCALA_VERSION}-${KAFKA_VERSION}.tgz /tmp/kafka.tgz
RUN echo "${KAFKA_TGZ_SHA512}  /tmp/kafka.tgz" | sha512sum -c - \
    && tar -xzf /tmp/kafka.tgz -C /opt \
    && mv /opt/kafka_${KAFKA_SCALA_VERSION}-${KAFKA_VERSION} ${KAFKA_HOME} \
    && rm /tmp/kafka.tgz

COPY --from=debezium-connect /kafka/connect/debezium-connector-postgres ${KAFKA_HOME}/plugins/debezium-connector-postgres
COPY --from=apicurio-converter-builder /tmp/apicurio-converter/libs ${KAFKA_HOME}/plugins/apicurio-registry-converter

COPY datalabcontainer/dev/kafka/conf/ /tmp/kafka-conf/
RUN cp /tmp/kafka-conf/* ${KAFKA_HOME}/config/ \
    && rm -rf /tmp/kafka-conf

ENV MONGO_VERSION=7.0.14 \
    MONGO_HOME=/opt/mongodb

ADD https://fastdl.mongodb.org/linux/mongodb-linux-x86_64-ubuntu2204-${MONGO_VERSION}.tgz /tmp/mongodb.tgz
RUN tar -xzf /tmp/mongodb.tgz -C /opt \
    && mv /opt/mongodb-linux-x86_64-ubuntu2204-${MONGO_VERSION} ${MONGO_HOME} \
    && rm /tmp/mongodb.tgz

ENV MONGOSH_VERSION=2.3.2 \
    MONGOSH_HOME=/opt/mongosh

ARG MONGOSH_TGZ_SHA256=2711b71082897535dd2302f51c8c93233aac1dfe466b6982a70df25187a50933
ADD https://downloads.mongodb.com/compass/mongosh-${MONGOSH_VERSION}-linux-x64.tgz /tmp/mongosh.tgz
RUN echo "${MONGOSH_TGZ_SHA256}  /tmp/mongosh.tgz" | sha256sum -c - \
    && tar -xzf /tmp/mongosh.tgz -C /opt \
    && mv /opt/mongosh-${MONGOSH_VERSION}-linux-x64 ${MONGOSH_HOME} \
    && ln -sf ${MONGOSH_HOME}/bin/mongosh /usr/local/bin/mongosh \
    && rm /tmp/mongosh.tgz

# MinIO server binary (runs as an in-container service)
ARG MINIO_VERSION=RELEASE.2025-09-07T16-13-09Z
ARG MINIO_SHA256=7c5bd8512c6e966455b1d198209358b2d191c77a83ab377c4073281065fb855f
RUN curl -fsSL "https://github.com/minio/minio/releases/download/${MINIO_VERSION}/minio.linux-amd64.${MINIO_VERSION}" -o /usr/local/bin/minio \
    && echo "${MINIO_SHA256}  /usr/local/bin/minio" | sha256sum -c - \
    && chmod +x /usr/local/bin/minio

ENV HUDI_VERSION=0.15.0 \
    HUDI_SPARK_ARTIFACT=hudi-spark3.5-bundle_2.12 \
    ICEBERG_VERSION=1.6.1 \
    DELTA_VERSION=3.2.0

RUN curl -fsSL "https://repo1.maven.org/maven2/org/apache/hudi/${HUDI_SPARK_ARTIFACT}/${HUDI_VERSION}/${HUDI_SPARK_ARTIFACT}-${HUDI_VERSION}.jar" -o /opt/spark/jars/hudi-spark-bundle.jar \
    && curl -fsSL "https://repo1.maven.org/maven2/org/apache/iceberg/iceberg-spark-runtime-3.5_2.12/${ICEBERG_VERSION}/iceberg-spark-runtime-3.5_2.12-${ICEBERG_VERSION}.jar" -o /opt/spark/jars/iceberg-spark-runtime.jar \
    && curl -fsSL "https://repo1.maven.org/maven2/io/delta/delta-spark_2.12/${DELTA_VERSION}/delta-spark_2.12-${DELTA_VERSION}.jar" -o /opt/spark/jars/delta-spark.jar \
    && curl -fsSL "https://repo1.maven.org/maven2/io/delta/delta-storage/${DELTA_VERSION}/delta-storage-${DELTA_VERSION}.jar" -o /opt/spark/jars/delta-storage.jar

ENV LAB_APP_USER=datalab

# Create app user; keep root home separate
RUN useradd -m -s /bin/bash "${LAB_APP_USER}" \
    && mkdir -p /home/${LAB_APP_USER} \
    && chown -R ${LAB_APP_USER}:${LAB_APP_USER} /home/${LAB_APP_USER} \
    && echo "${LAB_APP_USER}:${LAB_APP_USER}" | chpasswd

COPY datalabcontainer/dev/hadoop/conf/ /tmp/hadoop-conf/
RUN cp /tmp/hadoop-conf/* ${HADOOP_HOME}/etc/hadoop/ \
    && chown -R ${LAB_APP_USER}:${LAB_APP_USER} ${HADOOP_HOME}/etc/hadoop \
    && rm -rf /tmp/hadoop-conf

# Python tooling
RUN pip install \
    "apache-airflow==${AIRFLOW_VERSION}" \
    --constraint "https://raw.githubusercontent.com/apache/airflow/constraints-${AIRFLOW_VERSION}/constraints-${AIRFLOW_PYTHON_MAJOR_MINOR}.txt"

RUN pip install \
    "dbt-core==1.8.7" "dbt-postgres==1.8.2" "dbt-duckdb==1.8.2" \
    "dbt-hive==1.8.0" "dbt-spark==1.8.0" \
    "confluent-kafka==2.5.0" \
    "psycopg2-binary==2.9.9" "pymongo==4.8.0" "redis==5.0.8" \
    "pyhive==0.7.0" "pyodbc==5.1.0" \
    "pytest" \
    "delta-spark==${DELTA_VERSION}"

# Use Spark-bundled PySpark to avoid external package hash/download drift.
RUN python3 - <<'PY'
import glob
from pathlib import Path

py4j = sorted(glob.glob("/opt/spark/python/lib/py4j-*-src.zip"))
if not py4j:
    raise SystemExit("py4j zip not found under /opt/spark/python/lib")
pth = Path("/usr/local/lib/python3.10/dist-packages/pyspark_local.pth")
pth.write_text("/opt/spark/python\n" + py4j[0] + "\n", encoding="utf-8")
print(f"wrote {pth} with {py4j[0]}")
PY

# pgAdmin is installed in an isolated venv to avoid dependency conflicts
# with Airflow and other stack packages in the main Python environment.
RUN python3 -m venv /opt/pgadmin4-venv \
    && /opt/pgadmin4-venv/bin/pip install --upgrade pip setuptools wheel \
    && /opt/pgadmin4-venv/bin/pip install "pgadmin4==9.12"

# Superset in an isolated venv to avoid dependency conflicts with Airflow.
RUN python3 -m venv /opt/superset-venv \
    && /opt/superset-venv/bin/pip install --upgrade pip wheel \
    && /opt/superset-venv/bin/pip install "setuptools<81" \
    && /opt/superset-venv/bin/pip install "apache-superset==4.1.2" "trino" "sqlalchemy-trino" "pillow" \
    && /opt/superset-venv/bin/pip install "marshmallow==3.21.3" "marshmallow-sqlalchemy==0.28.2"

# JupyterLab in an isolated venv with system packages enabled so notebooks can
# import the shared Spark/Python tooling already bundled in the image.
RUN python3 -m venv --system-site-packages /opt/jupyterlab-venv \
    && /opt/jupyterlab-venv/bin/pip install --upgrade pip setuptools wheel \
    && /opt/jupyterlab-venv/bin/pip install \
      "jupyterlab==4.2.7" \
      "ipykernel==6.29.5" \
      "pandas==2.2.2" \
    && /opt/jupyterlab-venv/bin/python -m ipykernel install --prefix=/opt/jupyterlab-venv --name data-lab-python --display-name "Python 3 (Data Lab)"

# Great Expectations in its own venv so validation dependencies do not bleed
# into the main Airflow runtime.
RUN python3 -m venv --system-site-packages /opt/gx-venv \
    && /opt/gx-venv/bin/pip install --upgrade pip setuptools wheel \
    && /opt/gx-venv/bin/pip install \
      "great_expectations==1.15.0" \
      "pandas==2.2.2"

# Database web UIs (image-time install to avoid npm downloads at runtime)
ENV DBUI_INSTALL_DIR=/opt/dbui \
    MONGO_EXPRESS_NPM_VERSION=1.0.0 \
    REDIS_COMMANDER_NPM_VERSION=0.9.0

RUN mkdir -p "${DBUI_INSTALL_DIR}" \
    && npm install --prefix "${DBUI_INSTALL_DIR}" --no-save --no-audit --no-fund --loglevel=error \
      "mongo-express@${MONGO_EXPRESS_NPM_VERSION}" \
      "redis-commander@${REDIS_COMMANDER_NPM_VERSION}" \
    && (npm cache clean --force >/dev/null 2>&1 || true) \
    && chmod -R a+rX "${DBUI_INSTALL_DIR}"

# Terraform (optional)
ARG TERRAFORM_ZIP_SHA256=3ff056b5e8259003f67fd0f0ed7229499cfb0b41f3ff55cc184088589994f7a5
ADD https://releases.hashicorp.com/terraform/1.7.5/terraform_1.7.5_linux_amd64.zip /tmp/terraform.zip
RUN echo "${TERRAFORM_ZIP_SHA256}  /tmp/terraform.zip" | sha256sum -c - \
    && unzip /tmp/terraform.zip -d /usr/local/bin \
    && rm /tmp/terraform.zip || true

# Default runtime user
USER ${LAB_APP_USER}
WORKDIR /home/${LAB_APP_USER}
RUN mkdir -p /home/${LAB_APP_USER}/runtime

# Final PATHs for non-login shells (login shells also source profile.d)
ENV SPARK_HOME=/opt/spark \
    HADOOP_HOME=/opt/hadoop \
    HADOOP_COMMON_LIB_NATIVE_DIR=/opt/hadoop/lib/native \
    HIVE_HOME=/opt/hive \
    TRINO_HOME=/opt/trino \
    KAFKA_HOME=/opt/kafka \
    MONGO_HOME=/opt/mongodb \
    RUNTIME_ROOT=/home/${LAB_APP_USER}/runtime \
    WORKSPACE=/home/${LAB_APP_USER} \
    LAKEHOUSE_STACK_ROOT=/home/${LAB_APP_USER}/lakehouse \
    LD_LIBRARY_PATH="/opt/hadoop/lib/native" \
    PATH="/home/${LAB_APP_USER}/app/bin:${PATH}:${SPARK_HOME}/bin:${HADOOP_HOME}/bin:${HIVE_HOME}/bin:${KAFKA_HOME}/bin:${MONGO_HOME}/bin"

# Ensure Desktop doesn't auto-group containers into a stack by default
LABEL com.docker.compose.project="" \
      com.docker.compose.service="" \
      com.docker.compose.oneoff=""

# Ensure login shells inherit the same PATH/custom variables
USER root
# Copy only the required project folders into the image (preserving folder names)
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} datalabcontainer/app /home/${LAB_APP_USER}/app
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} datalabconfig /home/${LAB_APP_USER}/datalabconfig
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/airflow /home/${LAB_APP_USER}/airflow
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/dbt /home/${LAB_APP_USER}/dbt
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/hadoop /home/${LAB_APP_USER}/hadoop
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/hive /home/${LAB_APP_USER}/hive
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/lakehouse /home/${LAB_APP_USER}/lakehouse
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/java /home/${LAB_APP_USER}/java
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/kafka /home/${LAB_APP_USER}/kafka
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/kafka_connect /home/${LAB_APP_USER}/kafka_connect
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/mongodb /home/${LAB_APP_USER}/mongodb
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/minio /home/${LAB_APP_USER}/minio
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/marquez /home/${LAB_APP_USER}/marquez
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/postgres /home/${LAB_APP_USER}/postgres
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/prometheus /home/${LAB_APP_USER}/prometheus
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/python /home/${LAB_APP_USER}/python
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/redis /home/${LAB_APP_USER}/redis
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/schema_registry /home/${LAB_APP_USER}/schema_registry
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/scala /home/${LAB_APP_USER}/scala
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/spark /home/${LAB_APP_USER}/spark
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/superset /home/${LAB_APP_USER}/superset
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/terraform /home/${LAB_APP_USER}/terraform
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/trino /home/${LAB_APP_USER}/trino
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/grafana /home/${LAB_APP_USER}/grafana
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/great_expectations /home/${LAB_APP_USER}/great_expectations
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} stacks/jupyter /home/${LAB_APP_USER}/jupyter
COPY --chown=${LAB_APP_USER}:${LAB_APP_USER} datalabcontainer/runtime /home/${LAB_APP_USER}/runtime
RUN find /home/${LAB_APP_USER}/app/bin -type f -exec chmod +x {} \; \
    && find /home/${LAB_APP_USER}/app/tech -type f -name "*.sh" -exec chmod +x {} \; \
    && find /home/${LAB_APP_USER}/app/scripts -type f -name "*.sh" -exec chmod +x {} \; \
    && find /home/${LAB_APP_USER}/datalabconfig -type f -name "*.sh" -exec chmod +x {} \;

RUN install -d /etc/profile.d

RUN cat <<'EOF' >/etc/profile.d/datalab-path.sh
# Data Lab environment and PATH additions (applied to all users)
export SPARK_HOME=/opt/spark
export HADOOP_HOME=/opt/hadoop
export HADOOP_COMMON_LIB_NATIVE_DIR=/opt/hadoop/lib/native
export HIVE_HOME=/opt/hive
export TRINO_HOME=/opt/trino
export KAFKA_HOME=/opt/kafka
export APICURIO_REGISTRY_HOME=/opt/apicurio-registry
export MARQUEZ_HOME=/opt/marquez
export MARQUEZ_WEB_HOME=/opt/marquez-web
export PROMETHEUS_HOME=/opt/prometheus
export GRAFANA_HOME=/opt/grafana
export OPENLINEAGE_SPARK_HOME=/opt/openlineage-spark
export MONGO_HOME=/opt/mongodb
export JAVA_HOME=/usr/lib/jvm/java-11-openjdk-amd64
export LD_LIBRARY_PATH="/opt/hadoop/lib/native:${LD_LIBRARY_PATH}"
export PATH="/home/datalab/app/bin:${PATH}"
# Force a shared workspace path so root and datalab use the same mounts
export WORKSPACE="/home/datalab"
export RUNTIME_ROOT="${WORKSPACE}/runtime"
export LAKEHOUSE_STACK_ROOT="${WORKSPACE}/lakehouse"
export AIRFLOW_HOME="${AIRFLOW_HOME:-${RUNTIME_ROOT}/airflow}"
export AIRFLOW__CORE__DAGS_FOLDER="${AIRFLOW__CORE__DAGS_FOLDER:-${DATALAB_AIRFLOW_DAGS_FOLDER:-${WORKSPACE}/airflow/dags}}"
export AIRFLOW__CORE__LOAD_EXAMPLES="${AIRFLOW__CORE__LOAD_EXAMPLES:-False}"
export AIRFLOW__CORE__EXECUTOR="${AIRFLOW__CORE__EXECUTOR:-LocalExecutor}"
export AIRFLOW__DATABASE__SQL_ALCHEMY_CONN="${AIRFLOW__DATABASE__SQL_ALCHEMY_CONN:-postgresql+psycopg2://${POSTGRES_USER:-admin}:${POSTGRES_PASSWORD:-admin}@localhost:${POSTGRES_PORT:-5432}/${POSTGRES_DB:-datalab}}"
export DBT_PROFILES_DIR="${WORKSPACE}/dbt"
export DBT_PACKAGE_INSTALL_PATH="${RUNTIME_ROOT}/dbt/dbt_packages"
export TF_DATA_DIR="${RUNTIME_ROOT}/terraform/.terraform"
export PATH="$JAVA_HOME/bin:$PATH:${SPARK_HOME}/bin:${HADOOP_HOME}/bin:${HADOOP_HOME}/sbin:${HIVE_HOME}/bin:${KAFKA_HOME}/bin:${MONGO_HOME}/bin"
EOF

RUN chmod 0644 /etc/profile.d/datalab-path.sh \
    && sed -i 's/\r$//' /etc/profile.d/datalab-path.sh \
    && printf '\n# Data Lab PATH additions\nif [ -f /etc/profile.d/datalab-path.sh ]; then\n  . /etc/profile.d/datalab-path.sh\nfi\n' >> /etc/bash.bashrc \
    && printf '\n# Hive CLI shortcuts\nif [ -f /etc/profile.d/hive-cli.sh ]; then\n  . /etc/profile.d/hive-cli.sh\nfi\n' >> /etc/bash.bashrc \
    && printf '\n# Data Lab PATH additions\nif [ -f /etc/profile.d/datalab-path.sh ]; then\n  . /etc/profile.d/datalab-path.sh\nfi\n' >> /home/${LAB_APP_USER}/.bashrc \
    && printf '\n# Hive CLI shortcuts\nif [ -f /etc/profile.d/hive-cli.sh ]; then\n  . /etc/profile.d/hive-cli.sh\nfi\n' >> /home/${LAB_APP_USER}/.bashrc \
    && printf '\n# Data Lab PATH additions\nif [ -f /etc/profile.d/datalab-path.sh ]; then\n  . /etc/profile.d/datalab-path.sh\nfi\n' >> /home/${LAB_APP_USER}/.profile \
    && printf '\n# Hive CLI shortcuts\nif [ -f /etc/profile.d/hive-cli.sh ]; then\n  . /etc/profile.d/hive-cli.sh\nfi\n' >> /home/${LAB_APP_USER}/.profile \
    && chown ${LAB_APP_USER}:${LAB_APP_USER} /home/${LAB_APP_USER}/.bashrc /home/${LAB_APP_USER}/.profile

RUN cat <<'EOF' >/etc/profile.d/hive-cli.sh
alias beeline='/opt/hive/bin/beeline'
# Default hive command connects to local HS2 (thrift/binary on 10000)
alias hive='bash /home/datalab/app/bin/hive'
alias hivehs2='/opt/hive/bin/beeline -u jdbc:hive2://localhost:10000/default -n datalab'
EOF
RUN sed -i 's/\r$//' /etc/profile.d/hive-cli.sh

# Entrypoint: fix permissions on host-mounted paths, then exec the given command
COPY datalabcontainer/dev/base/entrypoint.sh /usr/local/bin/datalab-entrypoint.sh
RUN sed -i 's/\r$//' /usr/local/bin/datalab-entrypoint.sh \
    && chmod +x /usr/local/bin/datalab-entrypoint.sh

RUN cat <<'EOF' >/usr/local/bin/datalab_app
#!/usr/bin/env bash
set -e

exec bash /home/datalab/app/start "$@"
EOF
RUN sed -i 's/\r$//' /usr/local/bin/datalab_app \
    && chmod +x /usr/local/bin/datalab_app

RUN cat <<'EOF' >/usr/local/bin/ui_services
#!/usr/bin/env bash
set -e

exec bash /home/datalab/app/ui_services "$@"
EOF
RUN sed -i 's/\r$//' /usr/local/bin/ui_services \
    && chmod +x /usr/local/bin/ui_services

RUN cat <<'EOF' >/usr/local/bin/datalab_config
#!/usr/bin/env bash
set -e

exec bash /home/datalab/datalabconfig/manage.sh "$@"
EOF
RUN sed -i 's/\r$//' /usr/local/bin/datalab_config \
    && chmod +x /usr/local/bin/datalab_config
ENTRYPOINT ["/usr/local/bin/datalab-entrypoint.sh"]

USER ${LAB_APP_USER}

# Keep the container alive by default; still allows overriding with `docker run ... <cmd>`
# Advertise the common service ports (map them on `docker run` as needed)
EXPOSE 4040 5432 6379 8080 8083 8084 8085 8086 8088 8090 8091 8181 8888 8891 9002 9004 9005 9083 9090 9092 9870 10000 10001 18080 27017
EXPOSE 3000 3001 5000 9095 9105
CMD ["sleep", "infinity"]
